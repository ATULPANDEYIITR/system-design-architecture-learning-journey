"use strict";

/**
 * CI/CD Architecture: Event-driven Pipeline and Release Controller
 *
 * Runtime: Node.js 20+
 * Dependencies: Node.js standard library only.
 *
 * Models:
 * - Event-driven pipeline execution
 * - Asynchronous DAG scheduling
 * - Concurrent independent jobs
 * - Build and test orchestration
 * - Security policy evaluation
 * - Artifact integrity
 * - Deployment environments
 * - Approval gates
 * - Release history
 * - Retry and failure handling
 */

const crypto = require("node:crypto");
const { EventEmitter } = require("node:events");
const fs = require("node:fs/promises");
const path = require("node:path");

const JobState = Object.freeze({
    PENDING: "PENDING",
    RUNNING: "RUNNING",
    SUCCESS: "SUCCESS",
    FAILED: "FAILED",
    SKIPPED: "SKIPPED"
});

const Environment = Object.freeze({
    DEVELOPMENT: "development",
    STAGING: "staging",
    PRODUCTION: "production"
});

class PipelineError extends Error {}
class ValidationError extends PipelineError {}
class PolicyError extends PipelineError {}
class IntegrityError extends PipelineError {}

function validateIdentifier(value, field) {
    if (
        typeof value !== "string" ||
        !/^[a-zA-Z0-9][a-zA-Z0-9._/-]{0,99}$/.test(value)
    ) {
        throw new ValidationError(`Invalid ${field}.`);
    }
}

function sha256(value) {
    return crypto
        .createHash("sha256")
        .update(value)
        .digest("hex");
}

function sleep(milliseconds) {
    return new Promise(resolve => setTimeout(resolve, milliseconds));
}

class Artifact {
    constructor(name, version, content) {
        validateIdentifier(name, "artifact name");
        validateIdentifier(version, "artifact version");

        this.name = name;
        this.version = version;
        this.content = content;
        this.checksum = sha256(content);
        Object.freeze(this);
    }

    verify() {
        return sha256(this.content) === this.checksum;
    }
}

class PipelineJob {
    constructor({
        id,
        stage,
        dependencies = [],
        execute,
        retries = 0,
        timeoutMs = 10000
    }) {
        validateIdentifier(id, "job ID");

        if (typeof execute !== "function") {
            throw new ValidationError("Job requires an execution function.");
        }

        if (!Number.isInteger(retries) || retries < 0 || retries > 10) {
            throw new ValidationError("Retries must be between 0 and 10.");
        }

        if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
            throw new ValidationError("Invalid job timeout.");
        }

        this.id = id;
        this.stage = stage;
        this.dependencies = [...dependencies];
        this.execute = execute;
        this.retries = retries;
        this.timeoutMs = timeoutMs;

        this.state = JobState.PENDING;
        this.attempts = 0;
        this.error = null;
        this.result = null;
        this.durationMs = 0;
    }
}

class Pipeline extends EventEmitter {
    constructor({ id, commit, branch, concurrency = 3 }) {
        super();

        validateIdentifier(id, "pipeline ID");

        if (!/^[a-f0-9]{7,64}$/i.test(commit)) {
            throw new ValidationError("Invalid commit identifier.");
        }

        if (!Number.isInteger(concurrency) || concurrency < 1 || concurrency > 32) {
            throw new ValidationError("Concurrency must be between 1 and 32.");
        }

        this.id = id;
        this.commit = commit;
        this.branch = branch;
        this.concurrency = concurrency;

        this.jobs = new Map();
        this.artifacts = new Map();
        this.completedStages = new Set();
        this.history = [];
        this.running = false;
        this.failed = false;
    }

    addJob(job) {
        if (!(job instanceof PipelineJob)) {
            throw new ValidationError("Expected a PipelineJob instance.");
        }

        if (this.jobs.has(job.id)) {
            throw new ValidationError(`Duplicate job: ${job.id}`);
        }

        this.jobs.set(job.id, job);
    }

    emitEvent(type, jobId = null, details = {}) {
        const event = Object.freeze({
            type,
            jobId,
            timestamp: new Date().toISOString(),
            pipelineId: this.id,
            ...details
        });

        this.history.push(event);
        this.emit(type, event);
    }

    validateGraph() {
        const indegree = new Map();
        const adjacency = new Map();

        for (const [id, job] of this.jobs) {
            indegree.set(id, 0);
            adjacency.set(id, []);

            if (new Set(job.dependencies).size !== job.dependencies.length) {
                throw new ValidationError(
                    `Duplicate dependency in job ${id}.`
                );
            }
        }

        for (const [id, job] of this.jobs) {
            for (const dependency of job.dependencies) {
                if (!this.jobs.has(dependency)) {
                    throw new ValidationError(
                        `Unknown dependency ${dependency} in ${id}.`
                    );
                }

                adjacency.get(dependency).push(id);
                indegree.set(id, indegree.get(id) + 1);
            }
        }

        const queue = [];

        for (const [id, degree] of indegree) {
            if (degree === 0) queue.push(id);
        }

        const order = [];

        while (queue.length) {
            const current = queue.shift();
            order.push(current);

            for (const dependent of adjacency.get(current)) {
                const next = indegree.get(dependent) - 1;
                indegree.set(dependent, next);

                if (next === 0) queue.push(dependent);
            }
        }

        if (order.length !== this.jobs.size) {
            throw new ValidationError("Pipeline dependency cycle detected.");
        }

        return order;
    }

    async executeWithTimeout(job) {
        const controller = new AbortController();

        let timeout;

        try {
            return await Promise.race([
                job.execute({
                    pipeline: this,
                    signal: controller.signal
                }),
                new Promise((_, reject) => {
                    timeout = setTimeout(() => {
                        controller.abort();
                        reject(new Error(`Timeout after ${job.timeoutMs}ms`));
                    }, job.timeoutMs);
                })
            ]);
        } finally {
            clearTimeout(timeout);
        }
    }

    async executeJob(job) {
        job.state = JobState.RUNNING;
        this.emitEvent("job:started", job.id);

        const started = performance.now();

        for (let attempt = 0; attempt <= job.retries; attempt++) {
            job.attempts++;

            try {
                job.result = await this.executeWithTimeout(job);
                job.state = JobState.SUCCESS;
                job.error = null;
                job.durationMs = performance.now() - started;

                this.completedStages.add(job.stage);

                this.emitEvent("job:succeeded", job.id, {
                    attempt: job.attempts,
                    durationMs: job.durationMs
                });

                return true;
            } catch (error) {
                job.error = error.message;

                this.emitEvent("job:attempt-failed", job.id, {
                    attempt: job.attempts,
                    error: error.message
                });

                if (attempt < job.retries) {
                    await sleep(100 * (attempt + 1));
                }
            }
        }

        job.state = JobState.FAILED;
        job.durationMs = performance.now() - started;

        this.emitEvent("job:failed", job.id, {
            error: job.error
        });

        return false;
    }

    async run() {
        if (this.running || this.history.length > 0) {
            throw new PipelineError("Pipeline execution is not repeatable.");
        }

        this.validateGraph();
        this.running = true;

        this.emitEvent("pipeline:started");

        const pending = new Set(this.jobs.keys());
        const running = new Map();

        try {
            while (pending.size || running.size) {
                const ready = [...pending]
                    .filter(id => {
                        const job = this.jobs.get(id);

                        return job.dependencies.every(
                            dependency =>
                                this.jobs.get(dependency).state === JobState.SUCCESS
                        );
                    });

                for (const id of [...pending]) {
                    const job = this.jobs.get(id);

                    const blocked = job.dependencies.some(dependency => {
                        const state = this.jobs.get(dependency).state;

                        return state === JobState.FAILED ||
                            state === JobState.SKIPPED;
                    });

                    if (blocked || this.failed) {
                        job.state = JobState.SKIPPED;
                        pending.delete(id);

                        this.emitEvent("job:skipped", id, {
                            reason: blocked
                                ? "Failed dependency"
                                : "Pipeline fail-fast policy"
                        });
                    }
                }

                if (this.failed) {
                    for (const id of [...pending]) {
                        const job = this.jobs.get(id);
                        job.state = JobState.SKIPPED;
                        pending.delete(id);
                    }
                }

                while (
                    !this.failed &&
                    running.size < this.concurrency &&
                    ready.length
                ) {
                    const id = ready.shift();

                    if (!pending.has(id)) continue;

                    pending.delete(id);

                    const job = this.jobs.get(id);

                    const promise = this.executeJob(job).then(success => ({
                        id,
                        success
                    }));

                    running.set(id, promise);
                }

                if (running.size === 0) {
                    if (pending.size) {
                        throw new PipelineError(
                            "Scheduler cannot make progress."
                        );
                    }
                    break;
                }

                const completed = await Promise.race(running.values());
                running.delete(completed.id);

                if (!completed.success) {
                    this.failed = true;
                }
            }

            const finalState = this.failed ? "FAILED" : "SUCCESS";

            this.emitEvent("pipeline:finished", null, {
                status: finalState
            });

            return finalState;
        } finally {
            this.running = false;
        }
    }

    addArtifact(artifact) {
        if (!(artifact instanceof Artifact)) {
            throw new ValidationError("Invalid artifact.");
        }

        if (this.artifacts.has(artifact.name)) {
            throw new ValidationError("Artifact already exists.");
        }

        this.artifacts.set(artifact.name, artifact);
    }

    report() {
        return {
            id: this.id,
            commit: this.commit,
            branch: this.branch,
            jobs: [...this.jobs.values()].map(job => ({
                id: job.id,
                stage: job.stage,
                state: job.state,
                attempts: job.attempts,
                durationMs: Number(job.durationMs.toFixed(3)),
                error: job.error
            })),
            artifacts: [...this.artifacts.values()].map(artifact => ({
                name: artifact.name,
                version: artifact.version,
                checksum: artifact.checksum,
                verified: artifact.verify()
            })),
            events: this.history
        };
    }
}

class ReleasePolicy {
    constructor({
        environment,
        allowedBranches,
        requiredStages,
        requireApproval,
        requiredApprovers = []
    }) {
        if (!Object.values(Environment).includes(environment)) {
            throw new ValidationError("Unknown environment.");
        }

        this.environment = environment;
        this.allowedBranches = new Set(allowedBranches);
        this.requiredStages = new Set(requiredStages);
        this.requireApproval = requireApproval;
        this.requiredApprovers = new Set(requiredApprovers);
    }

    evaluate(pipeline, artifact, approvals = []) {
        const reasons = [];

        if (!this.allowedBranches.has(pipeline.branch)) {
            reasons.push("Branch is not permitted.");
        }

        for (const stage of this.requiredStages) {
            if (!pipeline.completedStages.has(stage)) {
                reasons.push(`Missing stage: ${stage}`);
            }
        }

        if (!artifact || !artifact.verify()) {
            reasons.push("Artifact missing or integrity verification failed.");
        }

        const approvalSet = new Set(approvals);

        for (const approver of this.requiredApprovers) {
            if (!approvalSet.has(approver)) {
                reasons.push(`Missing approval: ${approver}`);
            }
        }

        if (!this.requireApproval && this.requiredApprovers.size > 0) {
            reasons.push(
                "Approval identities cannot be required when approval is disabled."
            );
        }

        return Object.freeze({
            eligible: reasons.length === 0,
            environment: this.environment,
            reasons
        });
    }
}

class DeploymentController {
    constructor() {
        this.deployments = new Map();
    }

    deploy(pipeline, artifact, policy, approvals = []) {
        const evaluation = policy.evaluate(
            pipeline,
            artifact,
            approvals
        );

        if (!evaluation.eligible) {
            throw new PolicyError(evaluation.reasons.join("; "));
        }

        const deployment = Object.freeze({
            id: crypto.randomUUID(),
            pipelineId: pipeline.id,
            commit: pipeline.commit,
            artifact: artifact.name,
            version: artifact.version,
            environment: policy.environment,
            deployedAt: new Date().toISOString(),
            status: "DEPLOYED"
        });

        this.deployments.set(policy.environment, deployment);

        return deployment;
    }
}

async function persistReport(report, filename) {
    const resolved = path.resolve(filename);

    // Reports contain operational metadata, not secrets or credentials.
    await fs.writeFile(
        resolved,
        JSON.stringify(report, null, 2),
        { encoding: "utf8", mode: 0o600 }
    );

    return resolved;
}

async function main() {
    const pipeline = new Pipeline({
        id: "release-2026-014",
        commit: "a8f91c2d73e4b5a6",
        branch: "main",
        concurrency: 3
    });

    for (const event of [
        "pipeline:started",
        "job:started",
        "job:succeeded",
        "job:failed",
        "pipeline:finished"
    ]) {
        pipeline.on(event, data => {
            process.stdout.write(
                `[EVENT] ${JSON.stringify(data)}\n`
            );
        });
    }

    pipeline.addJob(new PipelineJob({
        id: "compile",
        stage: "build",
        execute: async ({ pipeline }) => {
            await sleep(80);
            pipeline.addArtifact(new Artifact(
                "enterprise-api",
                "2.1.0",
                `binary:${pipeline.commit}:enterprise-api`
            ));

            return { compiler: "node-build", result: "success" };
        }
    }));

    pipeline.addJob(new PipelineJob({
        id: "unit-tests",
        stage: "test",
        dependencies: ["compile"],
        execute: async () => {
            await sleep(100);
            return {
                total: 120,
                passed: 120,
                failed: 0
            };
        }
    }));

    pipeline.addJob(new PipelineJob({
        id: "integration-tests",
        stage: "test",
        dependencies: ["compile"],
        execute: async () => {
            await sleep(120);
            return {
                api: "passed",
                database: "passed",
                cache: "passed"
            };
        }
    }));

    pipeline.addJob(new PipelineJob({
        id: "security-scan",
        stage: "security",
        dependencies: ["compile"],
        retries: 1,
        execute: async () => {
            await sleep(70);
            return {
                critical: 0,
                high: 0,
                medium: 1,
                low: 2
            };
        }
    }));

    pipeline.addJob(new PipelineJob({
        id: "package",
        stage: "package",
        dependencies: [
            "unit-tests",
            "integration-tests",
            "security-scan"
        ],
        execute: async () => {
            await sleep(60);
            return { package: "enterprise-api:2.1.0" };
        }
    }));

    pipeline.addJob(new PipelineJob({
        id: "release-verification",
        stage: "release",
        dependencies: ["package"],
        execute: async () => ({
            release_manifest: "verified",
            provenance: "recorded"
        })
    }));

    const status = await pipeline.run();

    console.log("\nPIPELINE STATUS:", status);

    if (status !== "SUCCESS") {
        throw new PipelineError("Release pipeline failed.");
    }

    const artifact = pipeline.artifacts.get("enterprise-api");

    const requiredStages = [
        "build",
        "test",
        "security",
        "package",
        "release"
    ];

    const controller = new DeploymentController();

    const stagingPolicy = new ReleasePolicy({
        environment: Environment.STAGING,
        allowedBranches: ["main", "release/2.1"],
        requiredStages,
        requireApproval: false
    });

    const staging = controller.deploy(
        pipeline,
        artifact,
        stagingPolicy
    );

    console.log("\nSTAGING:", staging);

    const productionPolicy = new ReleasePolicy({
        environment: Environment.PRODUCTION,
        allowedBranches: ["main"],
        requiredStages,
        requireApproval: true,
        requiredApprovers: ["release-manager", "security-lead"]
    });

    try {
        controller.deploy(
            pipeline,
            artifact,
            productionPolicy,
            ["release-manager"]
        );
    } catch (error) {
        console.log("\nEXPECTED POLICY BLOCK:", error.message);
    }

    const production = controller.deploy(
        pipeline,
        artifact,
        productionPolicy,
        ["release-manager", "security-lead"]
    );

    console.log("\nPRODUCTION:", production);

    const reportPath = await persistReport(
        pipeline.report(),
        path.join(process.cwd(), "cicd-report.json")
    );

    console.log("\nREPORT:", reportPath);

    const failingPipeline = new Pipeline({
        id: "failed-release-001",
        commit: "abcdef123456789",
        branch: "feature/broken"
    });

    failingPipeline.addJob(new PipelineJob({
        id: "build",
        stage: "build",
        execute: async () => {
            throw new Error("Compilation error.");
        },
        retries: 1
    }));

    failingPipeline.addJob(new PipelineJob({
        id: "test",
        stage: "test",
        dependencies: ["build"],
        execute: async () => ({ passed: true })
    }));

    const failureStatus = await failingPipeline.run();

    if (
        failureStatus !== "FAILED" ||
        failingPipeline.jobs.get("test").state !== JobState.SKIPPED
    ) {
        throw new Error("Failure propagation assertion failed.");
    }

    console.log("\nFAILURE HANDLING VERIFIED");
    console.log("ALL ASSERTIONS PASSED");
}

main().catch(error => {
    console.error("CI/CD EXECUTION ERROR:", error.message);
    process.exitCode = 1;
});
