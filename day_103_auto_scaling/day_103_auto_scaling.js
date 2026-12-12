"use strict";

/*
 * Horizontal Auto Scaling and Elasticity Simulator
 * Runtime: Node.js 18+
 *
 * Evaluates CPU utilization and queue depth and determines
 * the required horizontal scaling action.
 */

const readline = require("node:readline");

const POLICY = Object.freeze({
    cpuTarget: 70,
    scaleOutCpu: 75,
    scaleInCpu: 30,
    queueTarget: 20,
    scaleInQueue: 10
});

class AutoScaler {
    constructor(minReplicas, maxReplicas, maxStep) {
        if (!Number.isSafeInteger(minReplicas) || minReplicas < 1) {
            throw new Error("Minimum replicas must be a positive integer.");
        }

        if (!Number.isSafeInteger(maxReplicas) ||
            maxReplicas < minReplicas) {
            throw new Error("Invalid maximum replica count.");
        }

        if (!Number.isSafeInteger(maxStep) || maxStep < 1) {
            throw new Error("Scaling step must be a positive integer.");
        }

        this.minReplicas = minReplicas;
        this.maxReplicas = maxReplicas;
        this.maxStep = maxStep;
    }

    evaluate(current, cpu, queue, cooldownElapsed) {
        if (!Number.isSafeInteger(current) ||
            current < this.minReplicas ||
            current > this.maxReplicas) {
            throw new Error("Current replicas are outside configured limits.");
        }

        if (!Number.isFinite(cpu) || cpu < 0 || cpu > 100) {
            throw new Error("CPU must be between 0 and 100.");
        }

        if (!Number.isSafeInteger(queue) || queue < 0) {
            throw new Error("Queue depth must be a non-negative integer.");
        }

        if (typeof cooldownElapsed !== "boolean") {
            throw new Error("Cooldown status must be boolean.");
        }

        const cpuRequired = Math.ceil(
            current * cpu / POLICY.cpuTarget
        );

        const queueRequired = Math.ceil(
            queue / POLICY.queueTarget
        );

        const required = Math.min(
            this.maxReplicas,
            Math.max(
                this.minReplicas,
                cpuRequired,
                queueRequired
            )
        );

        const scaleOut =
            cpu >= POLICY.scaleOutCpu ||
            queue > current * POLICY.queueTarget;

        const scaleIn =
            cpu <= POLICY.scaleInCpu &&
            queue < current * POLICY.scaleInQueue;

        let desired = current;
        let action = "HOLD";
        let reason = "Workload is within the scaling hysteresis range.";

        if (scaleOut && current < this.maxReplicas) {
            desired = Math.min(
                required,
                current + this.maxStep,
                this.maxReplicas
            );

            if (desired > current) {
                action = "SCALE_OUT";
                reason = "High CPU utilization or excessive queue depth.";
            } else {
                reason = "Calculated demand is already satisfied.";
            }
        } else if (scaleIn && cooldownElapsed) {
            desired = Math.max(
                required,
                current - this.maxStep,
                this.minReplicas
            );

            if (desired < current) {
                action = "SCALE_IN";
                reason = "Low CPU utilization and low queue depth.";
            } else {
                reason = "Minimum capacity or calculated demand reached.";
            }
        } else if (scaleIn && !cooldownElapsed) {
            reason = "Scale-in cooldown period has not elapsed.";
        } else if (scaleOut) {
            reason = "Maximum replica capacity reached.";
        }

        const projectedCpu = Number(
            (cpu * current / desired).toFixed(2)
        );

        return Object.freeze({
            currentReplicas: current,
            desiredReplicas: desired,
            action,
            reason,
            projectedCpu
        });
    }
}

function parseBoolean(value) {
    if (value === "true") return true;
    if (value === "false") return false;
    throw new Error("Cooldown must be true or false.");
}

function parseArguments(args) {
    const values = {};

    for (let i = 0; i < args.length; i++) {
        const argument = args[i];

        if (!argument.startsWith("--")) {
            throw new Error(`Invalid argument: ${argument}`);
        }

        const key = argument.slice(2);

        if (!["current", "cpu", "queue", "min", "max",
            "step", "cooldown"].includes(key)) {
            throw new Error(`Unknown option: ${key}`);
        }

        if (values[key] !== undefined || i + 1 >= args.length) {
            throw new Error(`Missing or duplicate value for ${key}.`);
        }

        values[key] = args[++i];
    }

    const integer = (key, fallback) => {
        const value = values[key] ?? String(fallback);

        if (!/^\d+$/.test(value)) {
            throw new Error(`${key} must be an integer.`);
        }

        const parsed = Number(value);

        if (!Number.isSafeInteger(parsed)) {
            throw new Error(`${key} exceeds the safe integer range.`);
        }

        return parsed;
    };

    const cpu = Number(values.cpu);

    if (values.cpu === undefined || !Number.isFinite(cpu)) {
        throw new Error("A valid --cpu value is required.");
    }

    return {
        current: integer("current", 0),
        cpu,
        queue: integer("queue", 0),
        minimum: integer("min", 2),
        maximum: integer("max", 20),
        step: integer("step", 3),
        cooldown: parseBoolean(values.cooldown ?? "false")
    };
}

function main() {
    try {
        const args = parseArguments(process.argv.slice(2));

        const scaler = new AutoScaler(
            args.minimum,
            args.maximum,
            args.step
        );

        const result = scaler.evaluate(
            args.current,
            args.cpu,
            args.queue,
            args.cooldown
        );

        console.log("\nHORIZONTAL AUTO SCALING REPORT");
        console.log("========================================");
        console.log(`Current replicas : ${result.currentReplicas}`);
        console.log(`Desired replicas : ${result.desiredReplicas}`);
        console.log(`Scaling action   : ${result.action}`);
        console.log(`Reason           : ${result.reason}`);
        console.log(`Projected CPU    : ${result.projectedCpu}%`);
        console.log("========================================");

    } catch (error) {
        console.error(`Input error: ${error.message}`);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = { AutoScaler };
