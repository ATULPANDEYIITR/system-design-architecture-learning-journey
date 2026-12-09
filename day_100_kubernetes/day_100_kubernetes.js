"use strict";

/*
 * Kubernetes Event-Driven Workload Controller
 *
 * Runtime: Node.js 18+
 *
 * Implements:
 * - Deployment reconciliation
 * - Pod lifecycle and readiness
 * - Label-based service discovery
 * - Event-driven controller notifications
 * - Rolling deployment with surge limits
 * - CPU-based replica recommendations
 * - Resource admission
 * - Failure recovery
 * - Immutable workload specifications
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

class KubernetesError extends Error {}
class ValidationError extends KubernetesError {}
class CapacityError extends KubernetesError {}
class NotFoundError extends KubernetesError {}
class ConflictError extends KubernetesError {}

const PodPhase = Object.freeze({
    PENDING: "Pending",
    RUNNING: "Running",
    FAILED: "Failed",
    SUCCEEDED: "Succeeded"
});

const Strategy = Object.freeze({
    ROLLING_UPDATE: "RollingUpdate",
    RECREATE: "Recreate"
});

function assertInteger(value, name, minimum = 0) {
    if (!Number.isSafeInteger(value) || value < minimum) {
        throw new ValidationError(
            `${name} must be an integer >= ${minimum}`
        );
    }
}

function validateImage(image) {
    if (
        typeof image !== "string" ||
        image.length === 0 ||
        image.length > 512 ||
        /\s/.test(image)
    ) {
        throw new ValidationError("Invalid container image reference");
    }
}

function matchesSelector(labels, selector) {
    return Object.entries(selector).every(
        ([key, value]) => labels[key] === value
    );
}

function cloneObject(value) {
    return structuredClone(value);
}

class NodeResourcePool {
    constructor(name, cpu, memory) {
        if (
            !name ||
            !Number.isFinite(cpu) ||
            cpu <= 0 ||
            !Number.isSafeInteger(memory) ||
            memory <= 0
        ) {
            throw new ValidationError("Invalid node capacity");
        }

        this.name = name;
        this.capacity = Object.freeze({ cpu, memory });
        this.used = { cpu: 0, memory: 0 };
        this.allocations = new Map();
    }

    canAllocate(request) {
        return (
            this.used.cpu + request.cpu <= this.capacity.cpu + 1e-9 &&
            this.used.memory + request.memory <= this.capacity.memory
        );
    }

    allocate(podId, request) {
        if (this.allocations.has(podId)) {
            throw new ConflictError("Pod already allocated");
        }

        if (!this.canAllocate(request)) {
            throw new CapacityError(`Insufficient capacity: ${this.name}`);
        }

        this.used.cpu += request.cpu;
        this.used.memory += request.memory;
        this.allocations.set(podId, { ...request });
    }

    release(podId) {
        const allocation = this.allocations.get(podId);
        if (!allocation) return false;

        this.used.cpu -= allocation.cpu;
        this.used.memory -= allocation.memory;
        this.allocations.delete(podId);

        return true;
    }

    get utilization() {
        return {
            cpu: this.used.cpu / this.capacity.cpu,
            memory: this.used.memory / this.capacity.memory
        };
    }
}

class Pod {
    constructor({ id, namespace, labels, image, resources, revision }) {
        this.id = id;
        this.namespace = namespace;
        this.labels = Object.freeze({ ...labels });
        this.image = image;
        this.resources = Object.freeze({ ...resources });
        this.revision = revision;
        this.phase = PodPhase.PENDING;
        this.ready = false;
        this.node = null;
        this.restartCount = 0;
        this.createdAt = new Date();
        this.conditions = new Map([
            ["Initialized", false],
            ["Ready", false],
            ["Scheduled", false]
        ]);
    }

    start(node) {
        this.node = node;
        this.phase = PodPhase.RUNNING;
        this.ready = true;

        this.conditions.set("Initialized", true);
        this.conditions.set("Scheduled", true);
        this.conditions.set("Ready", true);
    }

    fail() {
        this.phase = PodPhase.FAILED;
        this.ready = false;
        this.conditions.set("Ready", false);
    }

    restart() {
        this.restartCount++;
        this.phase = PodPhase.RUNNING;
        this.ready = true;
        this.conditions.set("Ready", true);
    }

    toJSON() {
        return {
            id: this.id,
            namespace: this.namespace,
            image: this.image,
            revision: this.revision,
            phase: this.phase,
            ready: this.ready,
            node: this.node,
            restartCount: this.restartCount
        };
    }
}

class Deployment {
    constructor(spec) {
        const {
            name,
            namespace,
            labels,
            selector,
            replicas,
            image,
            resources,
            maxSurge = 1,
            maxUnavailable = 0,
            strategy = Strategy.ROLLING_UPDATE
        } = spec;

        if (!name || !namespace) {
            throw new ValidationError("Deployment identity is required");
        }

        assertInteger(replicas, "replicas");
        assertInteger(maxSurge, "maxSurge");
        assertInteger(maxUnavailable, "maxUnavailable");

        if (!selector || Object.keys(selector).length === 0) {
            throw new ValidationError("Selector cannot be empty");
        }

        if (!matchesSelector(labels, selector)) {
            throw new ValidationError("Selector does not match pod labels");
        }

        validateImage(image);

        if (
            !resources ||
            !Number.isFinite(resources.cpu) ||
            resources.cpu <= 0 ||
            !Number.isSafeInteger(resources.memory) ||
            resources.memory <= 0 ||
            resources.cpuLimit < resources.cpu ||
            resources.memoryLimit < resources.memory
        ) {
            throw new ValidationError("Invalid resource requirements");
        }

        if (!Object.values(Strategy).includes(strategy)) {
            throw new ValidationError("Unsupported deployment strategy");
        }

        if (
            strategy === Strategy.ROLLING_UPDATE &&
            maxSurge === 0 &&
            maxUnavailable === 0
        ) {
            throw new ValidationError("Invalid rolling update parameters");
        }

        this.name = name;
        this.namespace = namespace;
        this.labels = Object.freeze({ ...labels });
        this.selector = Object.freeze({ ...selector });
        this.desiredReplicas = replicas;
        this.image = image;
        this.resources = Object.freeze({ ...resources });
        this.maxSurge = maxSurge;
        this.maxUnavailable = maxUnavailable;
        this.strategy = strategy;
        this.revision = 1;
        this.history = [];
        this.paused = false;
    }

    get key() {
        return `${this.namespace}/${this.name}`;
    }
}

class KubernetesController extends EventEmitter {
    constructor() {
        super();
        this.nodes = new Map();
        this.deployments = new Map();
        this.pods = new Map();
        this.services = new Map();
        this.reconcileLocks = new Set();
        this.eventHistory = [];
    }

    emitEvent(type, payload) {
        const event = Object.freeze({
            id: crypto.randomUUID(),
            type,
            timestamp: new Date().toISOString(),
            payload: cloneObject(payload)
        });

        this.eventHistory.push(event);
        this.emit(type, event);
        this.emit("*", event);
    }

    addNode(node) {
        if (this.nodes.has(node.name)) {
            throw new ConflictError("Duplicate node");
        }

        this.nodes.set(node.name, node);
        this.emitEvent("NodeAdded", { name: node.name });
    }

    selectNode(pod) {
        const candidates = [...this.nodes.values()]
            .filter(node => node.canAllocate(pod.resources))
            .sort((a, b) => {
                const score = node =>
                    (node.capacity.cpu - node.used.cpu - pod.resources.cpu) /
                    node.capacity.cpu +
                    (node.capacity.memory - node.used.memory -
                        pod.resources.memory) / node.capacity.memory;

                return score(a) - score(b);
            });

        if (candidates.length === 0) {
            throw new CapacityError("No schedulable node found");
        }

        return candidates[0];
    }

    createPod(deployment, image = deployment.image) {
        const pod = new Pod({
            id: `${deployment.name}-${crypto.randomUUID().slice(0, 8)}`,
            namespace: deployment.namespace,
            labels: deployment.labels,
            image,
            resources: deployment.resources,
            revision: deployment.revision
        });

        const node = this.selectNode(pod);
        node.allocate(pod.id, pod.resources);
        pod.start(node.name);

        this.pods.set(pod.id, pod);

        this.emitEvent("PodScheduled", {
            pod: pod.id,
            node: node.name,
            image
        });

        return pod;
    }

    releasePod(pod) {
        if (pod.node) {
            this.nodes.get(pod.node)?.release(pod.id);
        }

        this.pods.delete(pod.id);
    }

    getDeploymentPods(deployment) {
        return [...this.pods.values()].filter(
            pod =>
                pod.namespace === deployment.namespace &&
                pod.labels &&
                pod.ownerDeployment === deployment.key
        );
    }

    async createDeployment(spec) {
        const deployment = new Deployment(spec);

        if (this.deployments.has(deployment.key)) {
            throw new ConflictError("Deployment already exists");
        }

        this.deployments.set(deployment.key, deployment);

        try {
            await this.reconcile(deployment);
        } catch (error) {
            for (const pod of this.getDeploymentPods(deployment)) {
                this.releasePod(pod);
            }

            this.deployments.delete(deployment.key);
            throw error;
        }

        this.emitEvent("DeploymentCreated", {
            name: deployment.key,
            replicas: deployment.desiredReplicas
        });

        return deployment;
    }

    async reconcile(deployment) {
        if (deployment.paused) return;

        if (this.reconcileLocks.has(deployment.key)) {
            throw new ConflictError("Concurrent reconciliation detected");
        }

        this.reconcileLocks.add(deployment.key);

        try {
            let pods = this.getDeploymentPods(deployment);

            while (pods.length < deployment.desiredReplicas) {
                const pod = this.createPod(deployment);
                pod.ownerDeployment = deployment.key;
                pods.push(pod);
            }

            while (pods.length > deployment.desiredReplicas) {
                const pod = pods.pop();
                this.releasePod(pod);
            }
        } finally {
            this.reconcileLocks.delete(deployment.key);
        }
    }

    async scale(namespace, name, replicas) {
        assertInteger(replicas, "replicas");

        const key = `${namespace}/${name}`;
        const deployment = this.deployments.get(key);

        if (!deployment) throw new NotFoundError("Deployment not found");

        const previous = deployment.desiredReplicas;
        deployment.desiredReplicas = replicas;

        try {
            await this.reconcile(deployment);
        } catch (error) {
            deployment.desiredReplicas = previous;
            throw error;
        }

        this.emitEvent("DeploymentScaled", {
            deployment: key,
            previous,
            replicas
        });
    }

    async rollingUpdate(namespace, name, newImage) {
        validateImage(newImage);

        const key = `${namespace}/${name}`;
        const deployment = this.deployments.get(key);

        if (!deployment) throw new NotFoundError("Deployment not found");

        const oldImage = deployment.image;
        const oldRevision = deployment.revision;
        const oldPods = this.getDeploymentPods(deployment);

        if (deployment.strategy === Strategy.RECREATE) {
            for (const pod of oldPods) this.releasePod(pod);

            deployment.image = newImage;
            deployment.revision++;

            try {
                await this.reconcile(deployment);
            } catch (error) {
                for (const pod of this.getDeploymentPods(deployment)) {
                    this.releasePod(pod);
                }

                deployment.image = oldImage;
                deployment.revision = oldRevision;
                await this.reconcile(deployment);
                throw error;
            }
        } else {
            const desired = deployment.desiredReplicas;
            const maximum = desired + deployment.maxSurge;

            if (desired === 0) {
                deployment.history.push(oldImage);
                deployment.image = newImage;
                deployment.revision++;
                this.emitEvent("DeploymentUpdated", {
                    deployment: key,
                    image: newImage
                });
                return;
            }

            const replacements = [];

            // This simulator creates replacement Pods before removing old Pods.
            // A failed allocation leaves the original workload untouched.
            try {
                while (replacements.length < desired) {
                    if (
                        oldPods.length + replacements.length >= maximum &&
                        replacements.length < desired
                    ) {
                        break;
                    }

                    const pod = this.createPod(deployment, newImage);
                    pod.ownerDeployment = key;
                    replacements.push(pod);
                }

                if (replacements.length !== desired) {
                    throw new CapacityError(
                        "Surge capacity is insufficient for atomic update"
                    );
                }
            } catch (error) {
                for (const pod of replacements) this.releasePod(pod);
                throw error;
            }

            deployment.history.push(oldImage);
            deployment.image = newImage;
            deployment.revision++;

            for (const pod of replacements) {
                pod.revision = deployment.revision;
            }

            for (const pod of oldPods) this.releasePod(pod);
        }

        this.emitEvent("DeploymentUpdated", {
            deployment: key,
            previousImage: oldImage,
            image: newImage,
            revision: deployment.revision
        });
    }

    async rollback(namespace, name) {
        const deployment = this.deployments.get(`${namespace}/${name}`);

        if (!deployment) throw new NotFoundError("Deployment not found");
        if (deployment.history.length === 0) {
            throw new ValidationError("No previous revision");
        }

        const previousImage = deployment.history.at(-1);
        await this.rollingUpdate(namespace, name, previousImage);
        deployment.history.pop();
    }

    addService(spec) {
        const { name, namespace, selector, port, targetPort } = spec;
        const key = `${namespace}/${name}`;

        if (!name || !namespace || !selector ||
            Object.keys(selector).length === 0) {
            throw new ValidationError("Invalid service specification");
        }

        if (
            !Number.isInteger(port) || port < 1 || port > 65535 ||
            !Number.isInteger(targetPort) ||
            targetPort < 1 || targetPort > 65535
        ) {
            throw new ValidationError("Invalid service ports");
        }

        if (this.services.has(key)) {
            throw new ConflictError("Service already exists");
        }

        this.services.set(key, Object.freeze({
            name,
            namespace,
            selector: Object.freeze({ ...selector }),
            port,
            targetPort
        }));

        this.emitEvent("ServiceCreated", { service: key });
    }

    endpoints(namespace, name) {
        const service = this.services.get(`${namespace}/${name}`);

        if (!service) throw new NotFoundError("Service not found");

        return [...this.pods.values()]
            .filter(pod =>
                pod.namespace === service.namespace &&
                pod.phase === PodPhase.RUNNING &&
                pod.ready &&
                matchesSelector(pod.labels, service.selector)
            )
            .map(pod => pod.id)
            .sort();
    }

    async failPod(podId) {
        const pod = this.pods.get(podId);

        if (!pod) throw new NotFoundError("Pod not found");

        pod.fail();
        const owner = pod.ownerDeployment;

        this.releasePod(pod);

        this.emitEvent("PodFailed", {
            pod: podId,
            deployment: owner
        });

        if (owner) {
            const deployment = this.deployments.get(owner);
            if (deployment) await this.reconcile(deployment);
        }
    }

    async autoscale(namespace, name, metrics) {
        const deployment = this.deployments.get(`${namespace}/${name}`);

        if (!deployment) throw new NotFoundError("Deployment not found");

        const {
            observedCPU,
            targetCPU,
            minReplicas,
            maxReplicas
        } = metrics;

        if (
            !Number.isFinite(observedCPU) ||
            observedCPU < 0 ||
            !Number.isFinite(targetCPU) ||
            targetCPU <= 0
        ) {
            throw new ValidationError("Invalid autoscaling metrics");
        }

        assertInteger(minReplicas, "minReplicas");
        assertInteger(maxReplicas, "maxReplicas");

        if (maxReplicas < minReplicas) {
            throw new ValidationError("Invalid scaling range");
        }

        const desired = Math.ceil(
            deployment.desiredReplicas * observedCPU / targetCPU
        );

        const bounded = Math.max(
            minReplicas,
            Math.min(maxReplicas, desired)
        );

        await this.scale(namespace, name, bounded);
        return bounded;
    }

    status() {
        return {
            nodes: [...this.nodes.values()].map(node => ({
                name: node.name,
                used: { ...node.used },
                capacity: node.capacity,
                utilization: node.utilization
            })),
            deployments: [...this.deployments.values()].map(d => {
                const pods = this.getDeploymentPods(d);

                return {
                    name: d.key,
                    desired: d.desiredReplicas,
                    current: pods.length,
                    ready: pods.filter(p => p.ready).length,
                    image: d.image,
                    revision: d.revision
                };
            }),
            pods: [...this.pods.values()].map(p => p.toJSON()),
            eventCount: this.eventHistory.length
        };
    }
}

async function main() {
    const cluster = new KubernetesController();

    cluster.on("*", event => {
        console.log(`[EVENT] ${event.type}`);
    });

    cluster.addNode(new NodeResourcePool("worker-1", 8, 8192));
    cluster.addNode(new NodeResourcePool("worker-2", 8, 8192));

    const deployment = await cluster.createDeployment({
        name: "payment-api",
        namespace: "production",
        labels: { app: "payment-api", tier: "backend" },
        selector: { app: "payment-api" },
        replicas: 3,
        image: "registry.example.com/payment-api:1.0",
        resources: {
            cpu: 0.5,
            memory: 256,
            cpuLimit: 1,
            memoryLimit: 512
        },
        maxSurge: 3,
        maxUnavailable: 0,
        strategy: Strategy.ROLLING_UPDATE
    });

    cluster.addService({
        name: "payment-service",
        namespace: "production",
        selector: { app: "payment-api" },
        port: 80,
        targetPort: 8080
    });

    console.log("\nINITIAL STATUS");
    console.log(JSON.stringify(cluster.status(), null, 2));

    console.log("\nSERVICE ENDPOINTS");
    console.log(cluster.endpoints("production", "payment-service"));

    await cluster.scale("production", "payment-api", 5);

    console.log("\nAUTOSCALING");
    console.log(await cluster.autoscale(
        "production",
        "payment-api",
        {
            observedCPU: 90,
            targetCPU: 60,
            minReplicas: 2,
            maxReplicas: 8
        }
    ));

    await cluster.rollingUpdate(
        "production",
        "payment-api",
        "registry.example.com/payment-api:2.0"
    );

    console.log("\nFAILURE RECOVERY");
    const firstPod = cluster.getDeploymentPods(deployment)[0];
    await cluster.failPod(firstPod.id);

    console.log("\nFINAL STATUS");
    console.log(JSON.stringify(cluster.status(), null, 2));

    try {
        await cluster.scale("production", "payment-api", -1);
    } catch (error) {
        console.log("Expected validation failure:", error.message);
    }

    console.log("\nSimulation completed.");
}

main().catch(error => {
    console.error("Controller failure:", error.message);
    process.exitCode = 1;
});
