'use strict';

/*
 * Cloud Computing Fundamentals
 * IaaS, PaaS and SaaS
 *
 * Event-driven cloud service evaluation engine.
 *
 * Features:
 * - Cloud service classification
 * - Resource lifecycle events
 * - Asynchronous provisioning
 * - Cost estimation
 * - Budget enforcement
 * - Shared responsibility evaluation
 * - Security policy checks
 * - Service-level monitoring
 * - JSON reporting
 *
 * Runtime: Node.js 18+
 */

const fs = require('node:fs/promises');
const { EventEmitter } = require('node:events');
const { randomUUID } = require('node:crypto');

class CloudError extends Error {
    constructor(message, code = 'CLOUD_ERROR') {
        super(message);
        this.name = 'CloudError';
        this.code = code;
    }
}

const ServiceModel = Object.freeze({
    IAAS: 'IaaS',
    PAAS: 'PaaS',
    SAAS: 'SaaS'
});

const ResourceState = Object.freeze({
    REQUESTED: 'REQUESTED',
    PROVISIONING: 'PROVISIONING',
    RUNNING: 'RUNNING',
    STOPPED: 'STOPPED',
    FAILED: 'FAILED',
    TERMINATED: 'TERMINATED'
});

const ServiceCatalog = Object.freeze({
    IaaS: {
        description: 'Managed infrastructure resources',
        control: 'High',
        examples: ['Virtual machines', 'Virtual networks', 'Block storage']
    },
    PaaS: {
        description: 'Managed application development platform',
        control: 'Medium',
        examples: ['Application runtime', 'Managed database', 'Deployment platform']
    },
    SaaS: {
        description: 'Ready-to-use software application',
        control: 'Low',
        examples: ['Email', 'CRM', 'Document management']
    }
});

const Responsibility = Object.freeze({
    PROVIDER: 'PROVIDER',
    CUSTOMER: 'CUSTOMER',
    SHARED: 'SHARED'
});

const ResponsibilityMatrix = Object.freeze({
    IaaS: {
        physicalInfrastructure: Responsibility.PROVIDER,
        virtualization: Responsibility.PROVIDER,
        operatingSystem: Responsibility.CUSTOMER,
        middleware: Responsibility.CUSTOMER,
        application: Responsibility.CUSTOMER,
        data: Responsibility.CUSTOMER,
        identityConfiguration: Responsibility.CUSTOMER
    },
    PaaS: {
        physicalInfrastructure: Responsibility.PROVIDER,
        virtualization: Responsibility.PROVIDER,
        operatingSystem: Responsibility.PROVIDER,
        middleware: Responsibility.PROVIDER,
        applicationRuntime: Responsibility.PROVIDER,
        application: Responsibility.CUSTOMER,
        data: Responsibility.CUSTOMER,
        identityConfiguration: Responsibility.SHARED
    },
    SaaS: {
        physicalInfrastructure: Responsibility.PROVIDER,
        virtualization: Responsibility.PROVIDER,
        operatingSystem: Responsibility.PROVIDER,
        middleware: Responsibility.PROVIDER,
        application: Responsibility.PROVIDER,
        data: Responsibility.SHARED,
        identityConfiguration: Responsibility.SHARED
    }
});

function validateString(value, field, maxLength = 100) {
    if (
        typeof value !== 'string' ||
        value.trim().length === 0 ||
        value.length > maxLength
    ) {
        throw new CloudError(`Invalid ${field}.`, 'VALIDATION_ERROR');
    }
}

function validateNumber(value, field, minimum, maximum) {
    if (
        typeof value !== 'number' ||
        !Number.isFinite(value) ||
        value < minimum ||
        value > maximum
    ) {
        throw new CloudError(`Invalid ${field}.`, 'VALIDATION_ERROR');
    }
}

function validateModel(model) {
    if (!Object.hasOwn(ServiceCatalog, model)) {
        throw new CloudError('Unsupported service model.');
    }
}

class CostEngine {
    static calculate(resource) {
        const hours = resource.monthlyHours;

        const compute =
            resource.cpu * resource.cpuRate * hours;

        const memory =
            resource.memoryGB * resource.memoryRate * hours;

        const storage =
            resource.storageGB * resource.storageRate;

        return Object.freeze({
            compute: Number(compute.toFixed(2)),
            memory: Number(memory.toFixed(2)),
            storage: Number(storage.toFixed(2)),
            total: Number((compute + memory + storage).toFixed(2))
        });
    }
}

class SecurityPolicy {
    static evaluate(resource) {
        const findings = [];

        if (!resource.encryptionEnabled) {
            findings.push('Storage encryption is disabled.');
        }

        if (!resource.mfaEnabled) {
            findings.push('Multi-factor authentication is disabled.');
        }

        if (resource.publicAccess) {
            findings.push('Public access requires explicit authorization.');
        }

        if (resource.environment === 'production' && !resource.backupEnabled) {
            findings.push('Production backups are not enabled.');
        }

        return Object.freeze({
            compliant: findings.length === 0,
            findings
        });
    }
}

class CloudResource {
    constructor(configuration) {
        validateString(configuration.name, 'resource name');
        validateModel(configuration.model);

        validateNumber(configuration.cpu, 'CPU', 1, 256);
        validateNumber(configuration.memoryGB, 'memory', 1, 4096);
        validateNumber(configuration.storageGB, 'storage', 1, 100000);
        validateNumber(configuration.monthlyHours, 'monthly hours', 0, 744);

        this.id = randomUUID();
        this.name = configuration.name;
        this.model = configuration.model;

        this.cpu = configuration.cpu;
        this.memoryGB = configuration.memoryGB;
        this.storageGB = configuration.storageGB;
        this.monthlyHours = configuration.monthlyHours;

        this.cpuRate = configuration.cpuRate ?? 0.05;
        this.memoryRate = configuration.memoryRate ?? 0.006;
        this.storageRate = configuration.storageRate ?? 0.12;

        for (const [name, rate] of Object.entries({
            cpuRate: this.cpuRate,
            memoryRate: this.memoryRate,
            storageRate: this.storageRate
        })) {
            validateNumber(rate, name, 0, 10000);
        }

        this.environment = configuration.environment ?? 'development';

        if (!['development', 'testing', 'production'].includes(this.environment)) {
            throw new CloudError('Invalid environment.');
        }

        this.encryptionEnabled = configuration.encryptionEnabled ?? false;
        this.mfaEnabled = configuration.mfaEnabled ?? false;
        this.publicAccess = configuration.publicAccess ?? false;
        this.backupEnabled = configuration.backupEnabled ?? false;

        this.state = ResourceState.REQUESTED;
        this.createdAt = new Date().toISOString();
    }
}

class CloudPlatform extends EventEmitter {
    constructor({ monthlyBudget, region }) {
        super();

        validateNumber(monthlyBudget, 'monthly budget', 0, 1e12);
        validateString(region, 'region');

        this.monthlyBudget = monthlyBudget;
        this.region = region;

        this.resources = new Map();
        this.eventHistory = [];
    }

    publish(event, payload) {
        const record = Object.freeze({
            event,
            timestamp: new Date().toISOString(),
            payload
        });

        this.eventHistory.push(record);
        this.emit(event, record);
    }

    currentMonthlyCost() {
        let total = 0;

        for (const resource of this.resources.values()) {
            if (
                resource.state !== ResourceState.TERMINATED &&
                resource.state !== ResourceState.FAILED
            ) {
                total += CostEngine.calculate(resource).total;
            }
        }

        return Number(total.toFixed(2));
    }

    async provision(resource) {
        if (!(resource instanceof CloudResource)) {
            throw new CloudError('Invalid resource object.');
        }

        if (this.resources.has(resource.id)) {
            throw new CloudError('Duplicate resource identifier.');
        }

        const estimate = CostEngine.calculate(resource);

        if (this.currentMonthlyCost() + estimate.total > this.monthlyBudget) {
            throw new CloudError('Provisioning rejected: budget exceeded.');
        }

        resource.state = ResourceState.PROVISIONING;

        this.publish('resource:provisioning', {
            id: resource.id,
            model: resource.model
        });

        try {
            // Simulates an asynchronous provider operation.
            await Promise.resolve();

            resource.state = ResourceState.RUNNING;
            this.resources.set(resource.id, resource);

            this.publish('resource:running', {
                id: resource.id,
                estimatedCost: estimate.total
            });

            return resource;
        } catch (error) {
            resource.state = ResourceState.FAILED;

            this.publish('resource:failed', {
                id: resource.id,
                reason: error.message
            });

            throw error;
        }
    }

    getResource(id) {
        const resource = this.resources.get(id);

        if (!resource) {
            throw new CloudError('Resource not found.', 'NOT_FOUND');
        }

        return resource;
    }

    stop(id) {
        const resource = this.getResource(id);

        if (resource.state !== ResourceState.RUNNING) {
            throw new CloudError('Only running resources can be stopped.');
        }

        resource.state = ResourceState.STOPPED;
        this.publish('resource:stopped', { id });
    }

    start(id) {
        const resource = this.getResource(id);

        if (resource.state !== ResourceState.STOPPED) {
            throw new CloudError('Only stopped resources can be started.');
        }

        resource.state = ResourceState.RUNNING;
        this.publish('resource:started', { id });
    }

    terminate(id) {
        const resource = this.getResource(id);

        if (resource.state === ResourceState.TERMINATED) {
            throw new CloudError('Resource is already terminated.');
        }

        resource.state = ResourceState.TERMINATED;
        this.publish('resource:terminated', { id });
    }

    evaluate(resource) {
        return Object.freeze({
            resourceId: resource.id,
            model: resource.model,
            estimatedCost: CostEngine.calculate(resource),
            security: SecurityPolicy.evaluate(resource),
            responsibilities: ResponsibilityMatrix[resource.model]
        });
    }

    generateReport() {
        const inventory = [...this.resources.values()].map(resource => ({
            id: resource.id,
            name: resource.name,
            model: resource.model,
            state: resource.state,
            cost: CostEngine.calculate(resource),
            security: SecurityPolicy.evaluate(resource)
        }));

        return {
            generatedAt: new Date().toISOString(),
            region: this.region,
            monthlyBudget: this.monthlyBudget,
            projectedMonthlyCost: this.currentMonthlyCost(),
            resources: inventory,
            events: this.eventHistory
        };
    }
}

async function runTests(platform) {
    const resource = new CloudResource({
        name: 'Test Application Server',
        model: ServiceModel.IAAS,
        cpu: 2,
        memoryGB: 8,
        storageGB: 100,
        monthlyHours: 100,
        encryptionEnabled: true,
        mfaEnabled: true,
        backupEnabled: true
    });

    await platform.provision(resource);

    if (resource.state !== ResourceState.RUNNING) {
        throw new Error('Provisioning test failed.');
    }

    const evaluation = platform.evaluate(resource);

    if (!evaluation.security.compliant) {
        throw new Error('Security evaluation test failed.');
    }

    platform.stop(resource.id);
    platform.start(resource.id);
    platform.terminate(resource.id);

    if (resource.state !== ResourceState.TERMINATED) {
        throw new Error('Termination test failed.');
    }

    try {
        new CloudResource({
            name: 'Invalid Server',
            model: 'UNKNOWN',
            cpu: 2,
            memoryGB: 4,
            storageGB: 20,
            monthlyHours: 100
        });

        throw new Error('Invalid model was accepted.');
    } catch (error) {
        if (error.message === 'Invalid model was accepted.') {
            throw error;
        }
    }

    console.log('All JavaScript tests passed.');
}

async function main() {
    const platform = new CloudPlatform({
        monthlyBudget: 5000,
        region: 'ap-south-1'
    });

    platform.on('resource:running', event => {
        console.log('RESOURCE RUNNING:', event.payload.id);
    });

    platform.on('resource:failed', event => {
        console.error('RESOURCE FAILURE:', event.payload.reason);
    });

    const configurations = [
        {
            name: 'Virtual Machine',
            model: ServiceModel.IAAS,
            cpu: 4,
            memoryGB: 16,
            storageGB: 200,
            monthlyHours: 200,
            encryptionEnabled: true,
            mfaEnabled: true,
            backupEnabled: true
        },
        {
            name: 'Managed Application Platform',
            model: ServiceModel.PAAS,
            cpu: 2,
            memoryGB: 8,
            storageGB: 100,
            monthlyHours: 180,
            encryptionEnabled: true,
            mfaEnabled: true,
            backupEnabled: true
        },
        {
            name: 'Business Software',
            model: ServiceModel.SAAS,
            cpu: 1,
            memoryGB: 4,
            storageGB: 50,
            monthlyHours: 150,
            encryptionEnabled: false,
            mfaEnabled: false,
            backupEnabled: false
        }
    ];

    for (const configuration of configurations) {
        const resource = new CloudResource(configuration);

        await platform.provision(resource);

        console.log(
            JSON.stringify(platform.evaluate(resource), null, 2)
        );
    }

    console.log('\nSERVICE CATALOG');

    console.log(JSON.stringify(ServiceCatalog, null, 2));

    await runTests(platform);

    const report = platform.generateReport();

    await fs.writeFile(
        'cloud_computing_report.json',
        JSON.stringify(report, null, 2),
        { encoding: 'utf8', mode: 0o600 }
    );

    console.log('\nREPORT CREATED');
    console.log(JSON.stringify({
        region: report.region,
        monthlyBudget: report.monthlyBudget,
        projectedMonthlyCost: report.projectedMonthlyCost,
        resourceCount: report.resources.length
    }, null, 2));
}

main().catch(error => {
    console.error('Cloud platform execution failed:', error.message);
    process.exitCode = 1;
});
