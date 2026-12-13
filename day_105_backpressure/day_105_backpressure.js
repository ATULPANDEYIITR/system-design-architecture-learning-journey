"use strict";

/**
 * Bounded queue backpressure simulator.
 *
 * Implements admission control, bounded buffering, service limits,
 * rejection accounting, and overload metrics.
 */

class BackpressureController {
    constructor(capacity, serviceRate) {
        this.validateInteger(capacity, "capacity", 1);
        this.validateInteger(serviceRate, "serviceRate", 0);

        this.capacity = capacity;
        this.serviceRate = serviceRate;
        this.queue = 0;

        this.metrics = {
            accepted: 0,
            processed: 0,
            rejected: 0,
            peakQueue: 0,
            remaining: 0
        };
    }

    validateInteger(value, name, minimum) {
        if (!Number.isSafeInteger(value) || value < minimum) {
            throw new RangeError(
                `${name} must be a safe integer >= ${minimum}.`
            );
        }
    }

    submit(incoming) {
        this.validateInteger(incoming, "incoming", 0);

        const available = this.capacity - this.queue;
        const accepted = Math.min(incoming, available);
        const rejected = incoming - accepted;

        this.queue += accepted;

        this.metrics.accepted += accepted;
        this.metrics.rejected += rejected;

        this.metrics.peakQueue = Math.max(
            this.metrics.peakQueue,
            this.queue
        );

        return { accepted, rejected };
    }

    process() {
        const processed = Math.min(
            this.queue,
            this.serviceRate
        );

        this.queue -= processed;
        this.metrics.processed += processed;

        return processed;
    }

    simulate(arrivals, ticks) {
        this.validateInteger(arrivals, "arrivals", 0);
        this.validateInteger(ticks, "ticks", 1);

        for (let tick = 1; tick <= ticks; tick++) {
            const admission = this.submit(arrivals);
            const processed = this.process();

            console.log(
                `Tick ${String(tick).padStart(3)} | ` +
                `Incoming: ${String(arrivals).padStart(5)} | ` +
                `Accepted: ${String(admission.accepted).padStart(5)} | ` +
                `Processed: ${String(processed).padStart(5)} | ` +
                `Rejected: ${String(admission.rejected).padStart(5)} | ` +
                `Queue: ${String(this.queue).padStart(5)}`
            );
        }

        this.metrics.remaining = this.queue;
        return { ...this.metrics };
    }
}

function parseArguments(args) {
    const config = {
        arrivals: 15,
        service: 10,
        capacity: 20,
        ticks: 10
    };

    const mapping = {
        "--arrivals": "arrivals",
        "--service": "service",
        "--capacity": "capacity",
        "--ticks": "ticks"
    };

    for (let i = 0; i < args.length; i++) {
        const key = mapping[args[i]];

        if (!key) {
            throw new Error(`Unknown argument: ${args[i]}`);
        }

        if (i + 1 >= args.length) {
            throw new Error(`Missing value for ${args[i]}`);
        }

        const value = args[++i];

        if (!/^\d+$/.test(value)) {
            throw new Error(`Invalid integer for ${key}: ${value}`);
        }

        const parsed = Number(value);

        if (!Number.isSafeInteger(parsed)) {
            throw new Error(`${key} exceeds safe integer range.`);
        }

        config[key] = parsed;
    }

    return config;
}

function main() {
    const config = parseArguments(process.argv.slice(2));

    const controller = new BackpressureController(
        config.capacity,
        config.service
    );

    console.log("\nBACKPRESSURE SIMULATION");
    console.log("=".repeat(105));

    const metrics = controller.simulate(
        config.arrivals,
        config.ticks
    );

    const total = metrics.accepted + metrics.rejected;

    const rejectionRate = total === 0
        ? 0
        : (metrics.rejected / total) * 100;

    console.log("\nFINAL RESULTS");
    console.log("=".repeat(40));
    console.log(`Total accepted : ${metrics.accepted}`);
    console.log(`Total processed: ${metrics.processed}`);
    console.log(`Total rejected : ${metrics.rejected}`);
    console.log(`Peak queue     : ${metrics.peakQueue}`);
    console.log(`Remaining work : ${metrics.remaining}`);
    console.log(`Rejection rate : ${rejectionRate.toFixed(2)}%`);

    const status = metrics.rejected > 0
        ? "OVERLOADED"
        : metrics.remaining > 0
            ? "QUEUE PENDING"
            : "STABLE";

    console.log(`Status         : ${status}`);
    console.log("=".repeat(40));
}

try {
    main();
} catch (error) {
    console.error(`Error: ${error.message}`);
    process.exitCode = 1;
}
