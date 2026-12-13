"use strict";

/*
 * Rate Limiting Simulator
 *
 * Algorithms:
 * 1. Token Bucket
 * 2. Leaky Bucket
 * 3. Sliding Window
 *
 * Usage:
 * node rate_limiter.js token 10 5000 2
 *
 * Input:
 * One timestamp in milliseconds per line.
 */

const readline = require("readline");

class RateLimiter {
    constructor(algorithm, capacity, windowMs, rate) {
        if (!["token", "leaky", "sliding"].includes(algorithm)) {
            throw new Error("Unsupported algorithm.");
        }

        if (!Number.isSafeInteger(capacity) || capacity <= 0) {
            throw new Error("Capacity must be a positive safe integer.");
        }

        if (!Number.isSafeInteger(windowMs) || windowMs <= 0) {
            throw new Error("Window must be a positive safe integer.");
        }

        if (!Number.isFinite(rate) || rate <= 0) {
            throw new Error("Rate must be a finite positive number.");
        }

        this.algorithm = algorithm;
        this.capacity = capacity;
        this.windowMs = windowMs;
        this.rate = rate;

        this.tokens = capacity;
        this.water = 0;
        this.lastTimestamp = null;
        this.requests = [];
        this.head = 0;
    }

    allow(timestamp) {
        if (!Number.isSafeInteger(timestamp) || timestamp < 0) {
            throw new Error("Timestamp must be a non-negative safe integer.");
        }

        if (
            this.lastTimestamp !== null &&
            timestamp < this.lastTimestamp
        ) {
            throw new Error("Timestamps must be non-decreasing.");
        }

        switch (this.algorithm) {
            case "token":
                return this.tokenBucket(timestamp);

            case "leaky":
                return this.leakyBucket(timestamp);

            case "sliding":
                return this.slidingWindow(timestamp);

            default:
                throw new Error("Invalid algorithm.");
        }
    }

    tokenBucket(timestamp) {
        if (this.lastTimestamp !== null) {
            const elapsed = timestamp - this.lastTimestamp;

            this.tokens = Math.min(
                this.capacity,
                this.tokens + elapsed * this.rate / 1000
            );
        }

        this.lastTimestamp = timestamp;

        if (this.tokens >= 1) {
            this.tokens -= 1;
            return true;
        }

        return false;
    }

    leakyBucket(timestamp) {
        if (this.lastTimestamp !== null) {
            const elapsed = timestamp - this.lastTimestamp;

            this.water = Math.max(
                0,
                this.water - elapsed * this.rate / 1000
            );
        }

        this.lastTimestamp = timestamp;

        if (this.water + 1 <= this.capacity) {
            this.water += 1;
            return true;
        }

        return false;
    }

    slidingWindow(timestamp) {
        const cutoff = timestamp - this.windowMs;

        while (
            this.head < this.requests.length &&
            this.requests[this.head] <= cutoff
        ) {
            this.head++;
        }

        if (this.requests.length - this.head >= this.capacity) {
            return false;
        }

        this.requests.push(timestamp);

        // Periodically release consumed array entries.
        if (this.head >= 1024 && this.head * 2 >= this.requests.length) {
            this.requests = this.requests.slice(this.head);
            this.head = 0;
        }

        return true;
    }
}

function parseArguments() {
    const [algorithm, capacityText, windowText, rateText] =
        process.argv.slice(2);

    if (
        !algorithm ||
        capacityText === undefined ||
        windowText === undefined ||
        rateText === undefined
    ) {
        throw new Error(
            "Usage: node rate_limiter.js <token|leaky|sliding> " +
            "<capacity> <window_ms> <rate>"
        );
    }

    if (!/^[1-9]\d*$/.test(capacityText)) {
        throw new Error("Capacity must be a positive integer.");
    }

    if (!/^[1-9]\d*$/.test(windowText)) {
        throw new Error("Window must be a positive integer.");
    }

    if (!/^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(rateText)) {
        throw new Error("Invalid rate.");
    }

    const capacity = Number(capacityText);
    const windowMs = Number(windowText);
    const rate = Number(rateText);

    return new RateLimiter(
        algorithm,
        capacity,
        windowMs,
        rate
    );
}

async function main() {
    try {
        const limiter = parseArguments();

        const input = readline.createInterface({
            input: process.stdin,
            crlfDelay: Infinity
        });

        let lineNumber = 0;

        console.log("Timestamp(ms),Decision");

        for await (const line of input) {
            lineNumber++;

            const value = line.trim();

            if (value === "") {
                continue;
            }

            if (!/^(0|[1-9]\d*)$/.test(value)) {
                throw new Error(
                    `Invalid timestamp on line ${lineNumber}.`
                );
            }

            const timestamp = Number(value);

            if (!Number.isSafeInteger(timestamp)) {
                throw new Error(
                    `Timestamp exceeds safe integer range on line ${lineNumber}.`
                );
            }

            const accepted = limiter.allow(timestamp);

            console.log(
                `${timestamp},${accepted ? "ALLOW" : "DENY"}`
            );
        }
    } catch (error) {
        console.error(`Error: ${error.message}`);
        process.exitCode = 1;
    }
}

main();
