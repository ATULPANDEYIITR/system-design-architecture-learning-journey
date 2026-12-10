'use strict';

/**
 * Infrastructure as Code: Event-Driven Declarative Policy Engine.
 *
 * Demonstrates:
 * - Desired-state configuration
 * - Dependency resolution
 * - Asynchronous infrastructure operations
 * - Event-driven deployment lifecycle
 * - Plan generation
 * - Policy evaluation
 * - Drift detection
 * - Retry handling
 * - Deployment locking
 * - Idempotent resource operations
 */

const { EventEmitter } = require('node:events');
const { randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');

const ResourceTypes = Object.freeze({
    NETWORK: 'network',
    COMPUTE: 'compute',
    DATABASE: 'database',
    STORAGE: 'storage',
    SECURITY_GROUP: 'security_group'
});

const Actions = Object.freeze({
    CREATE: 'create',
    UPDATE: 'update',
    DELETE: 'delete',
    REPLACE: 'replace',
    NO_OP: 'no_op'
});

class InfrastructureError extends Error {
    constructor(message, code = 'INFRASTRUCTURE_ERROR') {
        super(message);
        this.name = 'InfrastructureError';
        this.code = code;
    }
}

function deepEqual(a, b) {
    return JSON.stringify(a) === JSON.stringify(b);
}

class Configuration {
    constructor(resources) {
        if (!Array.isArray(resources) || resources.length === 0) {
            throw new InfrastructureError(
                'Configuration must contain resources',
                'INVALID_CONFIGURATION'
            );
        }

        this.resources = new Map();

        for (const resource of resources) {
            this.validate(resource);

            if (this.resources.has(resource.name)) {
                throw new InfrastructureError(
                    `Duplicate resource: ${resource.name}`
                );
            }

            this.resources.set(resource.name, Object.freeze({
                ...resource,
                properties: Object.freeze({
                    ...resource.properties
                }),
                dependsOn: Object.freeze([
                    ...(resource.dependsOn || [])
                ]),
                immutable: Object.freeze([
                    ...(resource.immutable || [])
                ])
            }));
        }

        this.order = this.resolveDependencies();
    }

    validate(resource) {
        if (!resource || typeof resource !== 'object') {
            throw new InfrastructureError('Resource must be an object');
        }

        if (
            typeof resource.name !== 'string' ||
            !/^[a-zA-Z][a-zA-Z0-9_-]{0,62}$/.test(resource.name)
        ) {
            throw new InfrastructureError('Invalid resource name');
        }

        if (!Object.values(ResourceTypes).includes(resource.type)) {
            throw new InfrastructureError('Unsupported resource type');
        }

        if (
            !resource.properties ||
            typeof resource.properties !== 'object' ||
            Array.isArray(resource.properties)
        ) {
            throw new InfrastructureError('Invalid resource properties');
        }

        if (Object.hasOwn(resource.properties, 'password')) {
            throw new InfrastructureError(
                'Secrets must be supplied through a secret manager'
            );
        }

        if (resource.type === ResourceTypes.COMPUTE &&
            !resource.properties.instanceType) {
            throw new InfrastructureError(
                'Compute instance type is required'
            );
        }
    }

    resolveDependencies() {
        const completed = new Set();
        const active = new Set();
        const order = [];

        const visit = name => {
            if (active.has(name)) {
                throw new InfrastructureError(
                    `Dependency cycle detected: ${name}`
                );
            }

            if (completed.has(name)) {
                return;
            }

            const resource = this.resources.get(name);

            if (!resource) {
                throw new InfrastructureError(
                    `Unknown dependency: ${name}`
                );
            }

            active.add(name);

            for (const dependency of resource.dependsOn) {
                if (!this.resources.has(dependency)) {
                    throw new InfrastructureError(
                        `Missing dependency: ${dependency}`
                    );
                }

                visit(dependency);
            }

            active.delete(name);
            completed.add(name);
            order.push(name);
        };

        for (const name of this.resources.keys()) {
            visit(name);
        }

        return order;
    }
}

class SimulatedProvider extends EventEmitter {
    constructor() {
        super();
        this.resources = new Map();
    }

    async create(name, properties) {
        if (this.resources.has(name)) {
            throw new InfrastructureError(
                `Resource already exists: ${name}`
            );
        }

        const resource = {
            id: randomUUID(),
            properties: structuredClone(properties),
            createdAt: new Date().toISOString()
        };

        this.resources.set(name, resource);

        this.emit('resource.created', { name, id: resource.id });

        return resource;
    }

    async update(name, properties) {
        const current = this.resources.get(name);

        if (!current) {
            throw new InfrastructureError(
                `Cannot update missing resource: ${name}`
            );
        }

        current.properties = structuredClone(properties);

        this.emit('resource.updated', { name });

        return current;
    }

    async delete(name) {
        if (!this.resources.has(name)) {
            throw new InfrastructureError(
                `Cannot delete missing resource: ${name}`
            );
        }

        this.resources.delete(name);

        this.emit('resource.deleted', { name });
    }

    async inspect(name) {
        return this.resources.get(name) || null;
    }

    async injectDrift(name, property, value) {
        const resource = this.resources.get(name);

        if (!resource) {
            throw new InfrastructureError(`Unknown resource: ${name}`);
        }

        resource.properties[property] = value;
        this.emit('resource.drifted', { name, property });
    }
}

class PolicyEngine {
    constructor(policy = {}) {
        this.policy = {
            requireEncryption: true,
            prohibitPublicStorage: true,
            allowedRegions: ['ap-south-1', 'ap-southeast-1'],
            maxInstanceCount: 10,
            ...policy
        };
    }

    evaluate(configuration) {
        const violations = [];
        let computeCount = 0;

        for (const resource of configuration.resources.values()) {
            const properties = resource.properties;

            if (resource.type === ResourceTypes.COMPUTE) {
                computeCount++;

                if (
                    this.policy.allowedRegions.length &&
                    !this.policy.allowedRegions.includes(properties.region)
                ) {
                    violations.push(
                        `${resource.name}: region is not permitted`
                    );
                }
            }

            if (
                this.policy.requireEncryption &&
                [ResourceTypes.DATABASE, ResourceTypes.STORAGE].includes(
                    resource.type
                ) &&
                properties.encryption !== true
            ) {
                violations.push(
                    `${resource.name}: encryption is mandatory`
                );
            }

            if (
                this.policy.prohibitPublicStorage &&
                resource.type === ResourceTypes.STORAGE &&
                properties.publicAccess === true
            ) {
                violations.push(
                    `${resource.name}: public storage is prohibited`
                );
            }
        }

        if (computeCount > this.policy.maxInstanceCount) {
            violations.push('Compute resource limit exceeded');
        }

        return {
            permitted: violations.length === 0,
            violations
        };
    }
}

class DeploymentEngine extends EventEmitter {
    constructor(configuration, provider, state = {}) {
        super();

        this.configuration = configuration;
        this.provider = provider;
        this.state = new Map(Object.entries(state));
        this.locked = false;
    }

    createPlan() {
        const changes = [];

        for (const name of this.configuration.order) {
            const resource = this.configuration.resources.get(name);
            const current = this.state.get(name);

            if (!current) {
                changes.push({
                    name,
                    action: Actions.CREATE,
                    desired: resource.properties
                });
                continue;
            }

            if (deepEqual(current.properties, resource.properties)) {
                changes.push({
                    name,
                    action: Actions.NO_OP
                });
                continue;
            }

            const replacementRequired = resource.immutable.some(
                key => !deepEqual(
                    current.properties[key],
                    resource.properties[key]
                )
            );

            changes.push({
                name,
                action: replacementRequired
                    ? Actions.REPLACE
                    : Actions.UPDATE,
                desired: resource.properties
            });
        }

        for (const name of this.state.keys()) {
            if (!this.configuration.resources.has(name)) {
                changes.push({
                    name,
                    action: Actions.DELETE
                });
            }
        }

        return changes;
    }

    async withRetry(operation, attempts = 3) {
        let lastError;

        for (let attempt = 1; attempt <= attempts; attempt++) {
            try {
                return await operation();
            } catch (error) {
                lastError = error;

                if (attempt === attempts) {
                    break;
                }

                await new Promise(resolve =>
                    setTimeout(resolve, 25 * attempt)
                );
            }
        }

        throw lastError;
    }

    async apply(policyEngine) {
        if (this.locked) {
            throw new InfrastructureError(
                'Another deployment is active',
                'DEPLOYMENT_LOCKED'
            );
        }

        this.locked = true;

        try {
            const policyResult = policyEngine.evaluate(
                this.configuration
            );

            if (!policyResult.permitted) {
                throw new InfrastructureError(
                    `Policy violations: ${policyResult.violations.join('; ')}`
                );
            }

            const changes = this.createPlan();

            this.emit('deployment.started', {
                changeCount: changes.length
            });

            // Apply dependencies before dependent resources.
            for (const change of changes) {
                const { name, action } = change;

                if (action === Actions.NO_OP) {
                    continue;
                }

                if (action === Actions.DELETE) {
                    await this.withRetry(
                        () => this.provider.delete(name)
                    );

                    this.state.delete(name);
                } else {
                    if (action === Actions.REPLACE) {
                        await this.withRetry(
                            () => this.provider.delete(name)
                        );
                    }

                    const result = action === Actions.CREATE ||
                        action === Actions.REPLACE
                        ? await this.withRetry(
                            () => this.provider.create(
                                name,
                                change.desired
                            )
                        )
                        : await this.withRetry(
                            () => this.provider.update(
                                name,
                                change.desired
                            )
                        );

                    this.state.set(name, {
                        id: result.id,
                        properties: structuredClone(change.desired)
                    });
                }

                this.emit('deployment.resource.completed', {
                    name,
                    action
                });
            }

            this.emit('deployment.completed', {
                resources: this.state.size
            });

            return changes;
        } catch (error) {
            this.emit('deployment.failed', {
                message: error.message
            });

            throw error;
        } finally {
            this.locked = false;
        }
    }

    async detectDrift() {
        const differences = [];

        for (const [name, expected] of this.state) {
            const actual = await this.provider.inspect(name);

            if (!actual) {
                differences.push({
                    name,
                    type: 'MISSING'
                });
            } else if (
                !deepEqual(actual.properties, expected.properties)
            ) {
                differences.push({
                    name,
                    type: 'MODIFIED'
                });
            }
        }

        return differences;
    }

    async saveState(filename) {
        const serialized = Object.fromEntries(this.state);

        await fs.writeFile(
            filename,
            JSON.stringify(serialized, null, 2),
            { encoding: 'utf8', mode: 0o600 }
        );
    }
}

function createProductionConfiguration() {
    return new Configuration([
        {
            name: 'vpc',
            type: ResourceTypes.NETWORK,
            properties: {
                cidr: '10.0.0.0/16',
                region: 'ap-south-1'
            },
            immutable: ['cidr']
        },
        {
            name: 'web_security',
            type: ResourceTypes.SECURITY_GROUP,
            properties: {
                allowedPorts: [443],
                encrypted: true
            },
            dependsOn: ['vpc']
        },
        {
            name: 'web_server',
            type: ResourceTypes.COMPUTE,
            properties: {
                instanceType: 't3.medium',
                region: 'ap-south-1',
                monitoring: true
            },
            dependsOn: ['vpc', 'web_security'],
            immutable: ['instanceType']
        },
        {
            name: 'database',
            type: ResourceTypes.DATABASE,
            properties: {
                engine: 'postgresql',
                encryption: true,
                storageGB: 100
            },
            dependsOn: ['vpc']
        },
        {
            name: 'backup_storage',
            type: ResourceTypes.STORAGE,
            properties: {
                encryption: true,
                publicAccess: false,
                versioning: true
            }
        }
    ]);
}

async function runTests() {
    const configuration = createProductionConfiguration();
    const provider = new SimulatedProvider();

    const deployment = new DeploymentEngine(
        configuration,
        provider
    );

    const policy = new PolicyEngine();

    const events = [];

    deployment.on('deployment.resource.completed', event => {
        events.push(event);
    });

    const firstPlan = deployment.createPlan();

    if (firstPlan.length !== 5) {
        throw new Error('Unexpected initial plan');
    }

    await deployment.apply(policy);

    if (deployment.state.size !== 5) {
        throw new Error('Initial deployment failed');
    }

    const secondPlan = deployment.createPlan();

    if (!secondPlan.every(
        change => change.action === Actions.NO_OP
    )) {
        throw new Error('Deployment is not idempotent');
    }

    await provider.injectDrift(
        'web_server',
        'monitoring',
        false
    );

    const drift = await deployment.detectDrift();

    if (!drift.some(item => item.name === 'web_server')) {
        throw new Error('Drift was not detected');
    }

    await deployment.apply(policy);

    if ((await deployment.detectDrift()).length !== 0) {
        throw new Error('Drift correction failed');
    }

    const invalidConfiguration = new Configuration([
        {
            name: 'unsafe_storage',
            type: ResourceTypes.STORAGE,
            properties: {
                encryption: false,
                publicAccess: true
            }
        }
    ]);

    const invalidPolicy = new PolicyEngine();

    if (invalidPolicy.evaluate(invalidConfiguration).permitted) {
        throw new Error('Invalid configuration was permitted');
    }

    console.log('Tests passed.');
    console.log(`Completed resource events: ${events.length}`);
    console.log(`Managed resources: ${deployment.state.size}`);
}

async function main() {
    const configuration = createProductionConfiguration();
    const provider = new SimulatedProvider();
    const deployment = new DeploymentEngine(configuration, provider);

    const policy = new PolicyEngine();

    deployment.on('deployment.started', event =>
        console.log('Deployment started:', event)
    );

    deployment.on('deployment.completed', event =>
        console.log('Deployment completed:', event)
    );

    deployment.on('deployment.failed', event =>
        console.error('Deployment failed:', event)
    );

    console.log('Infrastructure plan:');

    for (const change of deployment.createPlan()) {
        console.log(`${change.action.toUpperCase()}: ${change.name}`);
    }

    await deployment.apply(policy);

    console.log('\nDrift detection:');
    console.log(await deployment.detectDrift());

    await deployment.saveState('infrastructure-state.json');

    console.log('\nInfrastructure state persisted.');
}

if (require.main === module) {
    const testMode = process.argv.includes('--test');

    (testMode ? runTests() : main()).catch(error => {
        console.error(`${error.name}: ${error.message}`);
        process.exitCode = 1;
    });
}

module.exports = {
    Configuration,
    SimulatedProvider,
    PolicyEngine,
    DeploymentEngine,
    ResourceTypes,
    Actions
};
