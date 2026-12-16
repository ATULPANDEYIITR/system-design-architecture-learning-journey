"use strict";

/*
 * REAL-TIME EVENT STREAMING HUB
 * Demonstrates WebSocket-style JSON messaging, SSE formatting,
 * event broadcasting, replay, subscriber management, and backpressure.
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { randomUUID } = require("node:crypto");

const MAX_PAYLOAD_BYTES = 64 * 1024;
const MAX_HISTORY = 1000;
const MAX_QUEUE_SIZE = 100;

class EventSubscriber {
    constructor(protocol) {
        if (!["websocket", "sse"].includes(protocol)) {
            throw new Error("Unsupported streaming protocol.");
        }

        this.id = randomUUID();
        this.protocol = protocol;
        this.queue = [];
        this.droppedEvents = 0;
        this.connected = true;
    }

    receive(event) {
        if (!this.connected) return;

        if (this.queue.length >= MAX_QUEUE_SIZE) {
            this.queue.shift();
            this.droppedEvents++;
        }

        this.queue.push(event);
    }

    consume() {
        return this.queue.shift() ?? null;
    }

    close() {
        this.connected = false;
        this.queue.length = 0;
    }
}

class EventStreamingHub {
    constructor() {
        this.nextId = 1;
        this.history = [];
        this.subscribers = new Map();
    }

    validateEvent(type, data) {
        if (typeof type !== "string" || type.length < 1 || type.length > 100) {
            throw new TypeError("Event type must contain 1-100 characters.");
        }

        if (
            data === null ||
            typeof data !== "object" ||
            Array.isArray(data)
        ) {
            throw new TypeError("Event data must be a JSON object.");
        }

        let serialized;

        try {
            serialized = JSON.stringify(data);
        } catch {
            throw new TypeError("Event data must be serializable.");
        }

        if (serialized === undefined) {
            throw new TypeError("Invalid event payload.");
        }

        if (Buffer.byteLength(serialized, "utf8") > MAX_PAYLOAD_BYTES) {
            throw new RangeError("Event payload exceeds 64 KB.");
        }

        return JSON.parse(serialized);
    }

    subscribe(protocol = "websocket") {
        const subscriber = new EventSubscriber(protocol);

        this.subscribers.set(subscriber.id, subscriber);

        console.log(
            `Connected: ${subscriber.id} (${subscriber.protocol})`
        );

        return subscriber;
    }

    publish(type, data) {
        const safeData = this.validateEvent(type, data);

        const event = Object.freeze({
            id: this.nextId++,
            type,
            data: safeData,
            timestamp: new Date().toISOString()
        });

        this.history.push(event);

        if (this.history.length > MAX_HISTORY) {
            this.history.shift();
        }

        for (const subscriber of this.subscribers.values()) {
            subscriber.receive(event);
        }

        console.log(`Published event ${event.id}`);

        return event;
    }

    replay(lastEventId = 0) {
        if (!Number.isSafeInteger(lastEventId) || lastEventId < 0) {
            throw new TypeError("Invalid event cursor.");
        }

        return this.history.filter(event => event.id > lastEventId);
    }

    unsubscribe(id) {
        const subscriber = this.subscribers.get(id);

        if (!subscriber) return false;

        subscriber.close();
        this.subscribers.delete(id);

        console.log(`Disconnected: ${id}`);

        return true;
    }

    formatWebSocketMessage(event) {
        return JSON.stringify(event);
    }

    formatSSE(event) {
        return [
            `id: ${event.id}`,
            `event: ${event.type}`,
            `data: ${JSON.stringify(event.data)}`,
            "",
            ""
        ].join("\n");
    }

    heartbeat() {
        return ": heartbeat\n\n";
    }

    statistics() {
        return {
            totalEvents: this.nextId - 1,
            historySize: this.history.length,
            activeSubscribers: this.subscribers.size,
            droppedEvents: [...this.subscribers.values()]
                .reduce((sum, subscriber) => sum + subscriber.droppedEvents, 0)
        };
    }
}

function drainSubscriber(subscriber) {
    const messages = [];

    while (true) {
        const event = subscriber.consume();

        if (event === null) break;

        messages.push(
            subscriber.protocol === "sse"
                ? subscriber.protocol === "sse"
                    ? [
                        `id: ${event.id}`,
                        `event: ${event.type}`,
                        `data: ${JSON.stringify(event.data)}`,
                        "",
                        ""
                    ].join("\n")
                    : JSON.stringify(event)
                : JSON.stringify(event)
        );
    }

    return messages;
}

function main() {
    const hub = new EventStreamingHub();

    const websocketClient = hub.subscribe("websocket");
    const sseClient = hub.subscribe("sse");

    console.log("\nREAL-TIME EVENT STREAMING DEMONSTRATION");
    console.log("=".repeat(48));

    const events = [
        ["system.status", { status: "online" }],
        ["sensor.temperature", { value: 26.5, unit: "C" }],
        ["sensor.humidity", { value: 62, unit: "%" }],
        ["system.alert", {
            level: "info",
            message: "All systems operational"
        }]
    ];

    for (const [type, data] of events) {
        hub.publish(type, data);
    }

    console.log("\nWEBSOCKET-STYLE JSON MESSAGES");
    console.log("-".repeat(48));

    for (const message of drainSubscriber(websocketClient)) {
        console.log(message);
    }

    console.log("\nSERVER-SENT EVENTS");
    console.log("-".repeat(48));

    for (const message of drainSubscriber(sseClient)) {
        process.stdout.write(message);
    }

    console.log("\nHEARTBEAT");
    console.log(hub.heartbeat());

    console.log("EVENT REPLAY AFTER ID 2");

    for (const event of hub.replay(2)) {
        console.log(JSON.stringify(event));
    }

    console.log("\nSTATISTICS");
    console.log(JSON.stringify(hub.statistics(), null, 2));

    hub.unsubscribe(websocketClient.id);
    hub.unsubscribe(sseClient.id);
}

try {
    main();
} catch (error) {
    console.error("Streaming application failed:", error.message);
    process.exitCode = 1;
}
