"use strict";

/*
 * Distributed Tracing with Node.js
 *
 * Demonstrates:
 * - W3C Trace Context propagation
 * - AsyncLocalStorage request context
 * - Parent-child span relationships
 * - Asynchronous service operations
 * - Trace sampling
 * - Events, attributes, and exception recording
 * - JSON trace export
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only
 */

const crypto = require("node:crypto");
const fs = require("node:fs/promises");
const { AsyncLocalStorage } = require("node:async_hooks");

const TRACEPARENT_REGEX =
    /^00-([0-9a-f]{32})-([0-9a-f]{16})-([0-9a-f]{2})$/;

function randomHex(bytes) {
    return crypto.randomBytes(bytes).toString("hex");
}

function validateTraceId(id) {
    return typeof id === "string" &&
        /^[0-9a-f]{32}$/.test(id) &&
        id !== "0".repeat(32);
}

function validateSpanId(id) {
    return typeof id === "string" &&
        /^[0-9a-f]{16}$/.test(id) &&
        id !== "0".repeat(16);
}

class SpanContext {
    constructor(traceId, spanId, flags = 1, remote = false) {
        if (!validateTraceId(traceId)) {
            throw new Error("Invalid trace ID");
        }

        if (!validateSpanId(spanId)) {
            throw new Error("Invalid span ID");
        }

        if (!Number.isInteger(flags) || flags < 0 || flags > 255) {
            throw new Error("Invalid trace flags");
        }

        this.traceId = traceId;
        this.spanId = spanId;
        this.flags = flags;
        this.remote = remote;
    }

    serialize() {
        return `00-${this.traceId}-${this.spanId}-${this.flags
            .toString(16).padStart(2, "0")}`;
    }

    static parse(header) {
        if (typeof header !== "string" || header.length > 128) {
            throw new Error("Invalid traceparent header");
        }

        const match = header.toLowerCase().match(TRACEPARENT_REGEX);

        if (!match) {
            throw new Error("Malformed W3C traceparent");
        }

        return new SpanContext(
            match[1],
            match[2],
            parseInt(match[3], 16),
            true
        );
    }
}

class Span {
    constructor(name, context, parentSpanId, attributes = {}) {
        if (!name || typeof name !== "string" || name.length > 128) {
            throw new Error("Invalid span name");
        }

        this.name = name;
        this.context = context;
        this.parentSpanId = parentSpanId;
        this.startTime = process.hrtime.bigint();
        this.endTime = null;
        this.status = "UNSET";
        this.attributes = { ...attributes };
        this.events = [];
        this.exception = null;
    }

    setAttribute(key, value) {
        if (!key || typeof key !== "string" || key.length > 128) {
            throw new Error("Invalid attribute key");
        }

        if (
            typeof value !== "string" &&
            typeof value !== "number" &&
            typeof value !== "boolean"
        ) {
            throw new TypeError("Attributes must be scalar");
        }

        if (typeof value === "number" && !Number.isFinite(value)) {
            throw new TypeError("Attribute number must be finite");
        }

        this.attributes[key] = value;
    }

    addEvent(name, attributes = {}) {
        this.events.push({
            name,
            timestamp: new Date().toISOString(),
            attributes: { ...attributes }
        });
    }

    recordException(error) {
        this.status = "ERROR";
        this.exception = error.name;

        this.addEvent("exception", {
            exception_type: error.name,
            message: String(error.message).slice(0, 512)
        });
    }

    finish() {
        if (this.endTime !== null) {
            throw new Error("Span already finished");
        }

        this.endTime = process.hrtime.bigint();
        this.status = this.status === "UNSET" ? "OK" : this.status;
    }

    get durationMs() {
        if (this.endTime === null) return null;

        return Number(this.endTime - this.startTime) / 1e6;
    }

    toJSON() {
        return {
            trace_id: this.context.traceId,
            span_id: this.context.spanId,
            parent_span_id: this.parentSpanId,
            name: this.name,
            start_time: this.startTime.toString(),
            end_time: this.endTime?.toString() ?? null,
            duration_ms: this.durationMs,
            status: this.status,
            attributes: this.attributes,
            events: this.events,
            exception: this.exception
        };
    }
}

class TraceExporter {
    constructor() {
        this.spans = [];
    }

    export(span) {
        this.spans.push(span);
    }

    async save(filePath = "javascript-traces.json") {
        await fs.writeFile(
            filePath,
            JSON.stringify(this.spans.map(s => s.toJSON()), null, 2),
            { encoding: "utf8", mode: 0o600 }
        );
    }

    findByTraceId(traceId) {
        return this.spans.filter(
            span => span.context.traceId === traceId
        );
    }
}

class Tracer {
    constructor(serviceName, exporter, samplingRate = 1.0) {
        if (!serviceName) throw new Error("Service name required");

        if (
            !Number.isFinite(samplingRate) ||
            samplingRate < 0 ||
            samplingRate > 1
        ) {
            throw new Error("Sampling rate must be between 0 and 1");
        }

        this.serviceName = serviceName;
        this.exporter = exporter;
        this.samplingRate = samplingRate;
        this.storage = new AsyncLocalStorage();
    }

    currentSpan() {
        return this.storage.getStore()?.span ?? null;
    }

    inject(context) {
        return {
            traceparent: context.serialize()
        };
    }

    extract(headers) {
        return SpanContext.parse(headers.traceparent);
    }

    async withSpan(name, operation, options = {}) {
        const active = this.currentSpan();
        const external = options.parentContext ?? null;

        if (active && external) {
            throw new Error("Cannot combine active and external parents");
        }

        const parentContext = active?.context ?? external;

        let context;
        let parentSpanId = null;

        if (parentContext) {
            context = new SpanContext(
                parentContext.traceId,
                randomHex(8),
                parentContext.flags
            );

            parentSpanId = parentContext.spanId;
        } else {
            const sampled = Math.random() < this.samplingRate;

            if (!sampled) {
                return operation(null);
            }

            context = new SpanContext(
                randomHex(16),
                randomHex(8),
                1
            );
        }

        if ((context.flags & 1) === 0) {
            return operation(null);
        }

        const span = new Span(
            name,
            context,
            parentSpanId,
            {
                "service.name": this.serviceName,
                ...(options.attributes ?? {})
            }
        );

        return this.storage.run({ span }, async () => {
            try {
                const result = await operation(span);

                if (span.status === "UNSET") {
                    span.status = "OK";
                }

                return result;
            } catch (error) {
                span.recordException(error);
                throw error;
            } finally {
                span.finish();
                this.exporter.export(span);
            }
        });
    }
}

class InventoryService {
    constructor(tracer) {
        this.tracer = tracer;
    }

    async reserve(orderId) {
        return this.tracer.withSpan(
            "inventory.reserve",
            async span => {
                span?.setAttribute("order.id", orderId);

                await new Promise(resolve => setTimeout(resolve, 12));

                span?.addEvent("inventory.reserved");

                return { reserved: true };
            }
        );
    }
}

class PaymentService {
    constructor(tracer) {
        this.tracer = tracer;
    }

    async charge(orderId) {
        return this.tracer.withSpan(
            "payment.charge",
            async span => {
                span?.setAttribute("order.id", orderId);

                await new Promise(resolve => setTimeout(resolve, 18));

                span?.addEvent("payment.authorized");

                return { paymentStatus: "AUTHORIZED" };
            }
        );
    }
}

class OrderService {
    constructor(tracer) {
        this.tracer = tracer;
        this.inventory = new InventoryService(tracer);
        this.payment = new PaymentService(tracer);
    }

    async createOrder(orderId) {
        return this.tracer.withSpan(
            "order.create",
            async span => {
                span?.setAttribute("order.id", orderId);
                span?.addEvent("request.accepted");

                const results = await Promise.all([
                    this.inventory.reserve(orderId),
                    this.payment.charge(orderId)
                ]);

                span?.addEvent("order.completed");

                return {
                    orderId,
                    inventory: results[0],
                    payment: results[1]
                };
            },
            {
                attributes: {
                    "http.request.method": "POST",
                    "http.route": "/orders"
                }
            }
        );
    }
}

async function main() {
    const exporter = new TraceExporter();

    const tracer = new Tracer(
        "order-api",
        exporter,
        1.0
    );

    const service = new OrderService(tracer);

    try {
        const result = await service.createOrder("ORD-2026-001");

        console.log("Order result:", result);
    } catch (error) {
        console.error("Request failed:", error.message);
    }

    console.log("\nRecorded spans:");

    for (const span of exporter.spans) {
        console.log({
            name: span.name,
            traceId: span.context.traceId,
            spanId: span.context.spanId,
            parentSpanId: span.parentSpanId,
            durationMs: span.durationMs,
            status: span.status
        });
    }

    await exporter.save();

    const root = exporter.spans.find(
        span => span.name === "order.create"
    );

    if (!root) {
        throw new Error("Root span was not recorded");
    }

    const related = exporter.findByTraceId(root.context.traceId);

    if (related.length !== 3) {
        throw new Error("Unexpected trace span count");
    }

    for (const span of related) {
        if (span !== root && span.parentSpanId !== root.context.spanId) {
            throw new Error("Invalid parent-child relationship");
        }
    }

    const header = tracer.inject(root.context);
    const remoteContext = tracer.extract(header);

    if (remoteContext.traceId !== root.context.traceId) {
        throw new Error("Trace propagation failed");
    }

    console.log("\nTrace propagation and assertions passed.");
    console.log("Exported javascript-traces.json");
}

main().catch(error => {
    console.error("Fatal error:", error);
    process.exitCode = 1;
});
