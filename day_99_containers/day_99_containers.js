"use strict";

/*
 * Docker Images and Containers
 * Event-driven container runtime and deployment policy simulator.
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 *
 * Demonstrates:
 * - Image registry and digest-based identity
 * - Container lifecycle
 * - EventEmitter-based runtime events
 * - Asynchronous image inspection
 * - Deployment admission policies
 * - CPU and memory allocation
 * - Port conflict detection
 * - Restart management
 * - Health monitoring
 * - Network and volume management
 * - Graceful shutdown
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");


class RuntimeError extends Error {}
class ValidationError extends RuntimeError {}
class ResourceError extends RuntimeError {}
class StateError extends RuntimeError {}
class PolicyError extends RuntimeError {}
class NotFoundError extends RuntimeError {}


const ContainerState = Object.freeze({
    CREATED: "created",
    RUNNING: "running",
    PAUSED: "paused",
    STOPPED: "stopped",
    FAILED: "failed",
    REMOVED: "removed"
});


const RestartPolicy = Object.freeze({
    NO: "no",
    ALWAYS: "always",
    ON_FAILURE: "on-failure",
    UNLESS_STOPPED: "unless-stopped"
});


function validateName(value, label) {
    if (
        typeof value !== "string" ||
        !/^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$/.test(value)
    ) {
        throw new ValidationError(`Invalid ${label}.`);
    }
}


function validateResourceLimits(resources) {
    if (
        !Number.isFinite(resources.cpu) ||
        resources.cpu <= 0 ||
        resources.cpu > 64
    ) {
        throw new ValidationError("Invalid CPU allocation.");
    }

    if (
        !Number.isInteger(resources.memoryMB) ||
        resources.memoryMB < 16 ||
        resources.memoryMB > 1048576
    ) {
        throw new ValidationError("Invalid memory allocation.");
    }
}


function createDigest(data) {
    return crypto
        .createHash("sha256")
        .update(data)
        .digest("hex");
}


class ImageRegistry extends EventEmitter {

    #images = new Map();

    register({ name, tag, layers, architecture = "amd64", vulnerabilities = 0 }) {
        validateName(name.replaceAll("/", "-"), "image name");
        validateName(tag, "image tag");

        if (!Array.isArray(layers) || layers.length === 0) {
            throw new ValidationError("Image requires at least one layer.");
        }

        if (
            !Number.isInteger(vulnerabilities) ||
            vulnerabilities < 0
        ) {
            throw new ValidationError("Invalid vulnerability count.");
        }

        if (!["amd64", "arm64"].includes(architecture)) {
            throw new ValidationError("Unsupported architecture.");
        }

        const reference = `${name}:${tag}`;

        if (this.#images.has(reference)) {
            throw new RuntimeError("Image reference already exists.");
        }

        const immutableLayers = Object.freeze(
            layers.map(layer => {
                if (typeof layer !== "string" || layer.length === 0) {
                    throw new ValidationError("Invalid image layer.");
                }

                return Object.freeze({
                    content: layer,
                    digest: createDigest(layer),
                    size: Buffer.byteLength(layer)
                });
            })
        );

        const digest = createDigest(
            immutableLayers.map(layer => layer.digest).join("")
        );

        const image = Object.freeze({
            name,
            tag,
            reference,
            digest,
            architecture,
            vulnerabilities,
            layers: immutableLayers,
            sizeBytes: immutableLayers.reduce(
                (total, layer) => total + layer.size,
                0
            ),
            createdAt: new Date().toISOString()
        });

        this.#images.set(reference, image);

        this.emit("image:registered", {
            reference,
            digest
        });

        return image;
    }

    tag(sourceReference, targetName, targetTag) {
        const source = this.get(sourceReference);

        const targetReference = `${targetName}:${targetTag}`;

        if (this.#images.has(targetReference)) {
            throw new RuntimeError("Target image reference already exists.");
        }

        const tagged = Object.freeze({
            ...source,
            name: targetName,
            tag: targetTag,
            reference: targetReference
        });

        this.#images.set(targetReference, tagged);

        this.emit("image:tagged", {
            source: sourceReference,
            target: targetReference,
            digest: source.digest
        });

        return tagged;
    }

    get(reference) {
        const image = this.#images.get(reference);

        if (!image) {
            throw new NotFoundError(`Image not found: ${reference}`);
        }

        return image;
    }

    async inspect(reference) {
        await new Promise(resolve => setImmediate(resolve));

        const image = this.get(reference);

        return {
            reference: image.reference,
            digest: image.digest,
            sizeBytes: image.sizeBytes,
            layerCount: image.layers.length,
            architecture: image.architecture,
            vulnerabilities: image.vulnerabilities
        };
    }

    list() {
        return [...this.#images.values()];
    }
}


class DeploymentPolicy {

    constructor({
        maximumVulnerabilities = 0,
        allowedArchitectures = ["amd64", "arm64"],
        requireDigest = true,
        allowedHostPorts = [8080, 8443, 9000],
        minimumMemoryMB = 64
    } = {}) {
        this.maximumVulnerabilities = maximumVulnerabilities;
        this.allowedArchitectures = new Set(allowedArchitectures);
        this.requireDigest = requireDigest;
        this.allowedHostPorts = new Set(allowedHostPorts);
        this.minimumMemoryMB = minimumMemoryMB;
    }

    evaluate(image, configuration) {
        const violations = [];

        if (
            image.vulnerabilities > this.maximumVulnerabilities
        ) {
            violations.push("IMAGE_VULNERABILITY_LIMIT_EXCEEDED");
        }

        if (!this.allowedArchitectures.has(image.architecture)) {
            violations.push("ARCHITECTURE_NOT_ALLOWED");
        }

        if (
            this.requireDigest &&
            configuration.imageDigest !== image.digest
        ) {
            violations.push("IMAGE_DIGEST_MISMATCH");
        }

        if (configuration.resources.memoryMB < this.minimumMemoryMB) {
            violations.push("MEMORY_BELOW_POLICY_MINIMUM");
        }

        for (const mapping of configuration.ports) {
            if (!this.allowedHostPorts.has(mapping.hostPort)) {
                violations.push(
                    `HOST_PORT_NOT_ALLOWED:${mapping.hostPort}`
                );
            }
        }

        return Object.freeze({
            accepted: violations.length === 0,
            violations: Object.freeze(violations)
        });
    }
}


class ContainerRuntime extends EventEmitter {

    #containers = new Map();
    #names = new Set();
    #volumes = new Map();
    #networks = new Map();

    #usedCPU = 0;
    #usedMemory = 0;

    constructor({
        registry,
        policy,
        hostCPU = 8,
        hostMemoryMB = 16384
    }) {
        super();

        if (!registry || !policy) {
            throw new ValidationError("Registry and policy are required.");
        }

        if (hostCPU <= 0 || hostMemoryMB <= 0) {
            throw new ValidationError("Invalid host capacity.");
        }

        this.registry = registry;
        this.policy = policy;
        this.hostCPU = hostCPU;
        this.hostMemoryMB = hostMemoryMB;
    }

    createVolume(name) {
        validateName(name, "volume name");

        if (this.#volumes.has(name)) {
            throw new RuntimeError("Volume already exists.");
        }

        const volume = new Map();

        this.#volumes.set(name, volume);

        this.emit("volume:created", { name });

        return volume;
    }

    createNetwork(name) {
        validateName(name, "network name");

        if (this.#networks.has(name)) {
            throw new RuntimeError("Network already exists.");
        }

        this.#networks.set(name, new Set());

        this.emit("network:created", { name });
    }

    createContainer(configuration) {
        const {
            name,
            imageReference,
            imageDigest,
            resources,
            ports = [],
            environment = {},
            volumes = [],
            restartPolicy = RestartPolicy.NO
        } = configuration;

        validateName(name, "container name");
        validateResourceLimits(resources);

        if (this.#names.has(name)) {
            throw new RuntimeError("Container name already exists.");
        }

        if (!Object.values(RestartPolicy).includes(restartPolicy)) {
            throw new ValidationError("Invalid restart policy.");
        }

        const image = this.registry.get(imageReference);

        for (const [key, value] of Object.entries(environment)) {
            if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(key)) {
                throw new ValidationError("Invalid environment key.");
            }

            if (typeof value !== "string" || value.length > 4096) {
                throw new ValidationError("Invalid environment value.");
            }
        }

        for (const port of ports) {
            if (
                !Number.isInteger(port.hostPort) ||
                !Number.isInteger(port.containerPort) ||
                port.hostPort < 1 ||
                port.hostPort > 65535 ||
                port.containerPort < 1 ||
                port.containerPort > 65535 ||
                !["tcp", "udp"].includes(port.protocol ?? "tcp")
            ) {
                throw new ValidationError("Invalid port mapping.");
            }
        }

        const normalizedPorts = ports.map(port => ({
            ...port,
            protocol: port.protocol ?? "tcp"
        }));

        for (const volumeName of volumes) {
            if (!this.#volumes.has(volumeName)) {
                throw new NotFoundError(`Unknown volume: ${volumeName}`);
            }
        }

        const admission = this.policy.evaluate(image, {
            imageDigest,
            resources,
            ports: normalizedPorts
        });

        if (!admission.accepted) {
            throw new PolicyError(
                `Deployment rejected: ${admission.violations.join(", ")}`
            );
        }

        this.#validatePortAvailability(normalizedPorts);

        const container = {
            id: crypto.randomUUID(),
            name,
            imageReference,
            imageDigest,
            resources: Object.freeze({ ...resources }),
            ports: Object.freeze(normalizedPorts),
            environment: Object.freeze({ ...environment }),
            volumes: Object.freeze([...volumes]),
            restartPolicy,
            state: ContainerState.CREATED,
            health: "starting",
            restartCount: 0,
            exitCode: null,
            createdAt: new Date().toISOString(),
            startedAt: null
        };

        this.#containers.set(container.id, container);
        this.#names.add(name);

        this.emit("container:created", {
            id: container.id,
            name,
            imageReference
        });

        return container.id;
    }

    #validatePortAvailability(ports, excludedId = null) {
        for (const candidate of ports) {
            for (const existing of this.#containers.values()) {
                if (
                    existing.id === excludedId ||
                    existing.state === ContainerState.REMOVED
                ) {
                    continue;
                }

                const conflict = existing.ports.some(port =>
                    port.hostPort === candidate.hostPort &&
                    port.protocol === candidate.protocol
                );

                if (conflict) {
                    throw new RuntimeError(
                        `Host port ${candidate.hostPort} is occupied.`
                    );
                }
            }
        }
    }

    getContainer(identifier) {
        const container = [...this.#containers.values()].find(
            item => item.id === identifier || item.name === identifier
        );

        if (!container || container.state === ContainerState.REMOVED) {
            throw new NotFoundError("Container not found.");
        }

        return container;
    }

    start(identifier) {
        const container = this.getContainer(identifier);

        if (![
            ContainerState.CREATED,
            ContainerState.STOPPED,
            ContainerState.FAILED
        ].includes(container.state)) {
            throw new StateError("Invalid container start transition.");
        }

        const { cpu, memoryMB } = container.resources;

        if (this.#usedCPU + cpu > this.hostCPU) {
            throw new ResourceError("Insufficient CPU capacity.");
        }

        if (this.#usedMemory + memoryMB > this.hostMemoryMB) {
            throw new ResourceError("Insufficient memory capacity.");
        }

        this.#usedCPU += cpu;
        this.#usedMemory += memoryMB;

        container.state = ContainerState.RUNNING;
        container.health = "healthy";
        container.startedAt = new Date().toISOString();
        container.exitCode = null;

        this.emit("container:started", {
            id: container.id,
            name: container.name
        });

        return container;
    }

    pause(identifier) {
        const container = this.getContainer(identifier);

        if (container.state !== ContainerState.RUNNING) {
            throw new StateError("Only running containers can be paused.");
        }

        container.state = ContainerState.PAUSED;

        this.emit("container:paused", { id: container.id });
    }

    resume(identifier) {
        const container = this.getContainer(identifier);

        if (container.state !== ContainerState.PAUSED) {
            throw new StateError("Only paused containers can resume.");
        }

        container.state = ContainerState.RUNNING;

        this.emit("container:resumed", { id: container.id });
    }

    stop(identifier, exitCode = 0) {
        const container = this.getContainer(identifier);

        if (![
            ContainerState.RUNNING,
            ContainerState.PAUSED
        ].includes(container.state)) {
            throw new StateError("Container is not running.");
        }

        if (!Number.isInteger(exitCode) || exitCode < 0 || exitCode > 255) {
            throw new ValidationError("Invalid exit code.");
        }

        this.#usedCPU -= container.resources.cpu;
        this.#usedMemory -= container.resources.memoryMB;

        container.state = exitCode === 0
            ? ContainerState.STOPPED
            : ContainerState.FAILED;

        container.health = "stopped";
        container.exitCode = exitCode;

        this.emit("container:stopped", {
            id: container.id,
            exitCode
        });

        return container;
    }

    simulateFailure(identifier, exitCode = 1) {
        const container = this.stop(identifier, exitCode);

        const shouldRestart =
            container.restartPolicy === RestartPolicy.ALWAYS ||
            (
                container.restartPolicy === RestartPolicy.ON_FAILURE &&
                exitCode !== 0
            ) ||
            (
                container.restartPolicy === RestartPolicy.UNLESS_STOPPED &&
                exitCode !== 0
            );

        if (shouldRestart) {
            container.restartCount++;
            return this.start(container.id);
        }

        return container;
    }

    remove(identifier) {
        const container = this.getContainer(identifier);

        if ([
            ContainerState.RUNNING,
            ContainerState.PAUSED
        ].includes(container.state)) {
            this.#usedCPU -= container.resources.cpu;
            this.#usedMemory -= container.resources.memoryMB;
        }

        container.state = ContainerState.REMOVED;
        container.health = "removed";

        this.#names.delete(container.name);

        for (const members of this.#networks.values()) {
            members.delete(container.id);
        }

        this.emit("container:removed", {
            id: container.id,
            name: container.name
        });
    }

    connect(identifier, networkName) {
        const container = this.getContainer(identifier);
        const network = this.#networks.get(networkName);

        if (!network) {
            throw new NotFoundError("Network not found.");
        }

        network.add(container.id);

        this.emit("network:connected", {
            container: container.name,
            network: networkName
        });
    }

    setHealth(identifier, healthy) {
        const container = this.getContainer(identifier);

        if (container.state !== ContainerState.RUNNING) {
            throw new StateError("Container is not running.");
        }

        container.health = healthy ? "healthy" : "unhealthy";

        this.emit("container:health", {
            id: container.id,
            health: container.health
        });
    }

    writeVolume(volumeName, path, content) {
        const volume = this.#volumes.get(volumeName);

        if (!volume) {
            throw new NotFoundError("Volume not found.");
        }

        if (
            typeof path !== "string" ||
            !path.startsWith("/") ||
            path.split("/").includes("..")
        ) {
            throw new ValidationError("Invalid volume path.");
        }

        volume.set(path, String(content));
    }

    readVolume(volumeName, path) {
        const volume = this.#volumes.get(volumeName);

        if (!volume || !volume.has(path)) {
            throw new NotFoundError("Volume data not found.");
        }

        return volume.get(path);
    }

    report() {
        return Object.freeze({
            totalContainers: [...this.#containers.values()].filter(
                c => c.state !== ContainerState.REMOVED
            ).length,
            running: [...this.#containers.values()].filter(
                c => c.state === ContainerState.RUNNING
            ).length,
            usedCPU: this.#usedCPU,
            availableCPU: this.hostCPU - this.#usedCPU,
            usedMemoryMB: this.#usedMemory,
            availableMemoryMB: this.hostMemoryMB - this.#usedMemory,
            images: this.registry.list().length,
            volumes: this.#volumes.size,
            networks: this.#networks.size
        });
    }
}


async function main() {
    const registry = new ImageRegistry();

    const runtime = new ContainerRuntime({
        registry,
        policy: new DeploymentPolicy({
            maximumVulnerabilities: 0,
            requireDigest: true,
            allowedHostPorts: [8080, 8443],
            minimumMemoryMB: 128
        }),
        hostCPU: 8,
        hostMemoryMB: 16384
    });

    const events = [
        "image:registered",
        "container:created",
        "container:started",
        "container:stopped",
        "container:removed",
        "container:health",
        "network:connected"
    ];

    for (const eventName of events) {
        runtime.on(eventName, event => {
            process.stdout.write(
                `[EVENT] ${eventName}: ${JSON.stringify(event)}\n`
            );
        });
    }

    const image = registry.register({
        name: "company/api",
        tag: "2.0.0",
        layers: [
            "python:3.13-slim",
            "runtime-dependencies",
            "api-application"
        ],
        vulnerabilities: 0,
        architecture: "amd64"
    });

    const inspection = await registry.inspect(image.reference);

    console.log("\nImage inspection:");
    console.log(inspection);

    runtime.createVolume("api-storage");
    runtime.createNetwork("internal-network");

    runtime.writeVolume(
        "api-storage",
        "/data/config.json",
        '{"mode":"production"}'
    );

    const containerId = runtime.createContainer({
        name: "api-production",
        imageReference: image.reference,
        imageDigest: image.digest,
        resources: {
            cpu: 2,
            memoryMB: 1024
        },
        ports: [{
            hostPort: 8080,
            containerPort: 8000,
            protocol: "tcp"
        }],
        environment: {
            APP_ENV: "production",
            LOG_LEVEL: "INFO"
        },
        volumes: ["api-storage"],
        restartPolicy: RestartPolicy.ON_FAILURE
    });

    runtime.connect(containerId, "internal-network");

    runtime.start(containerId);

    runtime.setHealth(containerId, true);

    runtime.pause(containerId);
    runtime.resume(containerId);

    runtime.simulateFailure(containerId, 1);

    console.log("\nContainer after restart:");
    console.log(runtime.getContainer(containerId));

    console.log("\nRuntime report:");
    console.log(runtime.report());

    runtime.stop(containerId, 0);
    runtime.remove(containerId);

    assert.equal(
        runtime.readVolume("api-storage", "/data/config.json"),
        '{"mode":"production"}'
    );

    assert.equal(runtime.report().usedCPU, 0);
    assert.equal(runtime.report().usedMemoryMB, 0);

    // Security policy must reject images with vulnerabilities.
    const unsafeImage = registry.register({
        name: "company/unsafe",
        tag: "1.0",
        layers: ["unsafe-application"],
        vulnerabilities: 5
    });

    assert.throws(() => {
        runtime.createContainer({
            name: "unsafe-container",
            imageReference: unsafeImage.reference,
            imageDigest: unsafeImage.digest,
            resources: { cpu: 1, memoryMB: 512 }
        });
    }, PolicyError);

    // Host port conflicts must prevent admission.
    const first = runtime.createContainer({
        name: "first-service",
        imageReference: image.reference,
        imageDigest: image.digest,
        resources: { cpu: 1, memoryMB: 256 },
        ports: [{ hostPort: 8443, containerPort: 443 }]
    });

    assert.throws(() => {
        runtime.createContainer({
            name: "second-service",
            imageReference: image.reference,
            imageDigest: image.digest,
            resources: { cpu: 1, memoryMB: 256 },
            ports: [{ hostPort: 8443, containerPort: 8443 }]
        });
    }, RuntimeError);

    runtime.remove(first);

    console.log("\nAll runtime assertions passed.");
}


main().catch(error => {
    console.error("Runtime failure:", error.message);
    process.exitCode = 1;
});
