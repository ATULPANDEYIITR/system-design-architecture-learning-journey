"use strict";

/*
 * Monitoring and Alerting Platform
 * Event-driven metric ingestion, threshold evaluation,
 * anomaly detection, alert correlation, and incident lifecycle.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const EventEmitter = require("node:events");
const crypto = require("node:crypto");
const fs = require("node:fs/promises");

const Severity = Object.freeze({
    INFO: "INFO",
    WARNING: "WARNING",
    CRITICAL: "CRITICAL"
});

const IncidentState = Object.freeze({
    OPEN: "OPEN",
    ACKNOWLEDGED: "ACKNOWLEDGED",
    INVESTIGATING: "INVESTIGATING",
    RESOLVED: "RESOLVED"
});

const AlertState = Object.freeze({
    FIRING: "FIRING",
    RESOLVED: "RESOLVED"
});

class ValidationError extends Error {
    constructor(message) {
        super(message);
        this.name = "ValidationError";
    }
}

class Metric {
    constructor({
        name,
        value,
        unit,
        source,
        timestamp = Date.now(),
        tags = {}
    }) {
        if (typeof name !== "string" || !name.trim()) {
            throw new ValidationError("Metric name is required");
        }

        if (!Number.isFinite(value)) {
            throw new ValidationError("Metric value must be finite");
        }

        if (!Number.isFinite(timestamp) || timestamp <= 0) {
            throw new ValidationError("Invalid timestamp");
        }

        if (!source || typeof source !== "string") {
            throw new ValidationError("Metric source is required");
        }

        if (!unit || typeof unit !== "string") {
            throw new ValidationError("Metric unit is required");
        }

        this.name = name;
        this.value = value;
        this.unit = unit;
        this.source = source;
        this.timestamp = timestamp;
        this.tags = Object.freeze({ ...tags });
        Object.freeze(this);
    }
}

class AlertRule {
    constructor({
        id,
        metric,
        operator,
        threshold,
        severity,
        duration = 1,
        enabled = true,
        description = ""
    }) {
        const operators = new Set([">", ">=", "<", "<=", "=="]);

        if (!id || !metric || !operators.has(operator)) {
            throw new ValidationError("Invalid alert rule");
        }

        if (!Number.isFinite(threshold)) {
            throw new ValidationError("Invalid threshold");
        }

        if (!Number.isInteger(duration) || duration < 1) {
            throw new ValidationError("Invalid duration");
        }

        if (!Object.values(Severity).includes(severity)) {
            throw new ValidationError("Invalid severity");
        }

        this.id = id;
        this.metric = metric;
        this.operator = operator;
        this.threshold = threshold;
        this.severity = severity;
        this.duration = duration;
        this.enabled = enabled;
        this.description = description;
    }

    evaluate(value) {
        switch (this.operator) {
            case ">": return value > this.threshold;
            case ">=": return value >= this.threshold;
            case "<": return value < this.threshold;
            case "<=": return value <= this.threshold;
            case "==": return value === this.threshold;
            default: return false;
        }
    }
}

class TimeSeriesStore {
    constructor(maxSamples = 1000, retentionMs = 3600000) {
        if (maxSamples < 1 || retentionMs < 1) {
            throw new ValidationError("Invalid storage configuration");
        }

        this.maxSamples = maxSamples;
        this.retentionMs = retentionMs;
        this.series = new Map();
    }

    append(metric) {
        const samples = this.series.get(metric.name) || [];

        samples.push(metric);

        // Remove expired observations before enforcing the sample limit.
        const cutoff = Date.now() - this.retentionMs;

        while (samples.length && samples[0].timestamp < cutoff) {
            samples.shift();
        }

        if (samples.length > this.maxSamples) {
            samples.splice(0, samples.length - this.maxSamples);
        }

        this.series.set(metric.name, samples);
    }

    latest(metricName) {
        const samples = this.series.get(metricName) || [];
        return samples.at(-1) || null;
    }

    statistics(metricName) {
        const samples = this.series.get(metricName) || [];

        if (!samples.length) {
            return { count: 0 };
        }

        const values = samples.map(item => item.value);
        const sum = values.reduce((a, b) => a + b, 0);

        return {
            count: values.length,
            minimum: Math.min(...values),
            maximum: Math.max(...values),
            average: sum / values.length
        };
    }

    snapshot() {
        return Object.fromEntries(
            [...this.series.entries()].map(([name, samples]) => [
                name,
                samples.map(sample => ({
                    value: sample.value,
                    unit: sample.unit,
                    source: sample.source,
                    timestamp: sample.timestamp
                }))
            ])
        );
    }
}

class AnomalyDetector {
    constructor(windowSize = 10, zThreshold = 2.5) {
        if (windowSize < 3 || zThreshold <= 0) {
            throw new ValidationError("Invalid detector configuration");
        }

        this.windowSize = windowSize;
        this.zThreshold = zThreshold;
        this.history = new Map();
    }

    observe(metric) {
        const history = this.history.get(metric.name) || [];

        if (history.length < 3) {
            history.push(metric.value);
            this.history.set(metric.name, history);
            return false;
        }

        const mean = history.reduce((a, b) => a + b, 0)
            / history.length;

        const variance = history.reduce(
            (sum, value) => sum + (value - mean) ** 2,
            0
        ) / history.length;

        const deviation = Math.sqrt(variance);

        const anomaly = deviation > 0 &&
            Math.abs(metric.value - mean) / deviation > this.zThreshold;

        history.push(metric.value);

        if (history.length > this.windowSize) {
            history.shift();
        }

        this.history.set(metric.name, history);

        return anomaly;
    }
}

class AlertManager {
    constructor() {
        this.alerts = new Map();
        this.activeRules = new Map();
        this.incidents = new Map();
    }

    trigger(rule, metric) {
        const existingId = this.activeRules.get(rule.id);

        if (existingId) {
            const existing = this.alerts.get(existingId);

            existing.currentValue = metric.value;
            existing.lastUpdated = metric.timestamp;

            return { alert: existing, created: false };
        }

        const alert = {
            id: crypto.randomUUID(),
            ruleId: rule.id,
            metric: metric.name,
            severity: rule.severity,
            threshold: rule.threshold,
            currentValue: metric.value,
            state: AlertState.FIRING,
            firstTriggered: metric.timestamp,
            lastUpdated: metric.timestamp
        };

        this.alerts.set(alert.id, alert);
        this.activeRules.set(rule.id, alert.id);

        const incident = [...this.incidents.values()].find(
            item =>
                item.state !== IncidentState.RESOLVED &&
                item.severity === rule.severity
        );

        let targetIncident = incident;

        if (!targetIncident) {
            targetIncident = {
                id: crypto.randomUUID(),
                title: `${rule.severity}: ${rule.id}`,
                severity: rule.severity,
                state: IncidentState.OPEN,
                alertIds: new Set(),
                assignedTo: null,
                createdAt: metric.timestamp,
                updatedAt: metric.timestamp,
                resolution: null
            };

            this.incidents.set(targetIncident.id, targetIncident);
        }

        targetIncident.alertIds.add(alert.id);
        targetIncident.updatedAt = metric.timestamp;

        return { alert, created: true };
    }

    recover(ruleId) {
        const alertId = this.activeRules.get(ruleId);

        if (!alertId) {
            return null;
        }

        const alert = this.alerts.get(alertId);

        alert.state = AlertState.RESOLVED;
        alert.lastUpdated = Date.now();

        this.activeRules.delete(ruleId);

        for (const incident of this.incidents.values()) {
            if (!incident.alertIds.has(alertId)) {
                continue;
            }

            const remaining = [...incident.alertIds].some(id =>
                this.alerts.get(id).state === AlertState.FIRING
            );

            if (!remaining) {
                incident.state = IncidentState.RESOLVED;
                incident.resolution = "All associated alerts recovered";
                incident.updatedAt = Date.now();
            }
        }

        return alert;
    }

    acknowledge(incidentId, operator) {
        const incident = this.getIncident(incidentId);

        if (incident.state === IncidentState.RESOLVED) {
            throw new ValidationError("Resolved incident cannot be acknowledged");
        }

        if (!operator || !operator.trim()) {
            throw new ValidationError("Operator identity is required");
        }

        incident.state = IncidentState.ACKNOWLEDGED;
        incident.assignedTo = operator;
        incident.updatedAt = Date.now();
    }

    investigate(incidentId) {
        const incident = this.getIncident(incidentId);

        if (![IncidentState.OPEN, IncidentState.ACKNOWLEDGED]
            .includes(incident.state)) {
            throw new ValidationError("Invalid incident transition");
        }

        incident.state = IncidentState.INVESTIGATING;
        incident.updatedAt = Date.now();
    }

    getIncident(id) {
        const incident = this.incidents.get(id);

        if (!incident) {
            throw new ValidationError("Incident not found");
        }

        return incident;
    }

    activeAlertCount() {
        return [...this.alerts.values()].filter(
            item => item.state === AlertState.FIRING
        ).length;
    }
}

class MonitoringEngine extends EventEmitter {
    constructor(rules, options = {}) {
        super();

        this.rules = new Map(rules.map(rule => [rule.id, rule]));

        if (this.rules.size !== rules.length) {
            throw new ValidationError("Duplicate rule IDs");
        }

        this.store = new TimeSeriesStore(
            options.maxSamples || 1000,
            options.retentionMs || 3600000
        );

        this.detector = new AnomalyDetector();
        this.alertManager = new AlertManager();
        this.conditions = new Map();

        this.processing = false;
    }

    async ingest(rawMetric) {
        if (this.processing) {
            throw new Error("Concurrent ingestion is not supported");
        }

        this.processing = true;

        try {
            const metric = rawMetric instanceof Metric
                ? rawMetric
                : new Metric(rawMetric);

            this.store.append(metric);

            this.emit("metric", metric);

            for (const rule of this.rules.values()) {
                if (!rule.enabled || rule.metric !== metric.name) {
                    continue;
                }

                const condition = rule.evaluate(metric.value);
                const history = this.conditions.get(rule.id) || [];

                history.push(condition);

                if (history.length > rule.duration) {
                    history.shift();
                }

                this.conditions.set(rule.id, history);

                const triggered = history.length === rule.duration &&
                    history.every(Boolean);

                if (triggered) {
                    const result = this.alertManager.trigger(rule, metric);

                    if (result.created) {
                        this.emit("alert", result.alert);
                    }
                } else {
                    const recovered = this.alertManager.recover(rule.id);

                    if (recovered) {
                        this.emit("recovery", recovered);
                    }
                }
            }

            if (this.detector.observe(metric)) {
                this.emit("anomaly", {
                    metric: metric.name,
                    value: metric.value,
                    source: metric.source
                });
            }

            return this.dashboard();
        } finally {
            this.processing = false;
        }
    }

    dashboard() {
        const metrics = {};

        for (const name of this.store.series.keys()) {
            metrics[name] = {
                latest: this.store.latest(name),
                statistics: this.store.statistics(name)
            };
        }

        return {
            generatedAt: new Date().toISOString(),
            metrics,
            activeAlerts: this.alertManager.activeAlertCount(),
            incidents: [...this.alertManager.incidents.values()].map(item => ({
                id: item.id,
                title: item.title,
                severity: item.severity,
                state: item.state,
                assignedTo: item.assignedTo,
                alertCount: item.alertIds.size
            }))
        };
    }

    async exportDashboard(filename) {
        if (!filename.endsWith(".json")) {
            throw new ValidationError("Expected a JSON output filename");
        }

        await fs.writeFile(
            filename,
            JSON.stringify(this.dashboard(), null, 2),
            { encoding: "utf8", mode: 0o600 }
        );
    }
}

function buildEngine() {
    const rules = [
        new AlertRule({
            id: "cpu-high",
            metric: "cpu_usage",
            operator: ">",
            threshold: 85,
            severity: Severity.CRITICAL,
            duration: 2,
            description: "Sustained high CPU utilization"
        }),
        new AlertRule({
            id: "memory-high",
            metric: "memory_usage",
            operator: ">",
            threshold: 90,
            severity: Severity.WARNING,
            duration: 2,
            description: "Sustained high memory utilization"
        }),
        new AlertRule({
            id: "latency-high",
            metric: "api_latency",
            operator: ">",
            threshold: 500,
            severity: Severity.CRITICAL,
            duration: 2,
            description: "Excessive API latency"
        })
    ];

    return new MonitoringEngine(rules);
}

async function main() {
    const engine = buildEngine();

    engine.on("alert", alert => {
        console.error(
            `[${alert.severity}] ${alert.metric}: ${alert.currentValue}`
        );
    });

    engine.on("recovery", alert => {
        console.log(`RECOVERED: ${alert.metric}`);
    });

    engine.on("anomaly", event => {
        console.warn("ANOMALY:", event);
    });

    engine.on("error", error => {
        console.error("Monitoring error:", error.message);
    });

    const observations = [
        ["cpu_usage", 40, "%"],
        ["memory_usage", 50, "%"],
        ["api_latency", 100, "ms"],
        ["cpu_usage", 90, "%"],
        ["cpu_usage", 94, "%"],
        ["memory_usage", 95, "%"],
        ["memory_usage", 96, "%"],
        ["api_latency", 650, "ms"],
        ["api_latency", 700, "ms"],
        ["cpu_usage", 55, "%"],
        ["memory_usage", 60, "%"],
        ["api_latency", 150, "ms"]
    ];

    for (const [name, value, unit] of observations) {
        await engine.ingest({
            name,
            value,
            unit,
            source: "production-api-01",
            tags: { environment: "production" }
        });
    }

    const dashboard = engine.dashboard();

    console.log("\nMONITORING DASHBOARD");
    console.log(JSON.stringify(dashboard, null, 2));

    const openIncident = [...engine.alertManager.incidents.values()]
        .find(item => item.state === IncidentState.OPEN);

    if (openIncident) {
        engine.alertManager.acknowledge(
            openIncident.id,
            "operations-team"
        );

        engine.alertManager.investigate(openIncident.id);
    }

    await engine.exportDashboard("monitoring_dashboard.json");
}

async function runTests() {
    const metric = new Metric({
        name: "cpu",
        value: 90,
        unit: "%",
        source: "test-host"
    });

    if (metric.value !== 90) {
        throw new Error("Metric test failed");
    }

    const rule = new AlertRule({
        id: "cpu-test",
        metric: "cpu",
        operator: ">",
        threshold: 80,
        severity: Severity.CRITICAL,
        duration: 2
    });

    const engine = new MonitoringEngine([rule]);

    let alertCount = 0;

    engine.on("alert", () => alertCount++);

    await engine.ingest({
        name: "cpu",
        value: 90,
        unit: "%",
        source: "test-host"
    });

    await engine.ingest({
        name: "cpu",
        value: 95,
        unit: "%",
        source: "test-host"
    });

    if (alertCount !== 1) {
        throw new Error("Sustained threshold test failed");
    }

    await engine.ingest({
        name: "cpu",
        value: 40,
        unit: "%",
        source: "test-host"
    });

    if (engine.alertManager.activeAlertCount() !== 0) {
        throw new Error("Alert recovery test failed");
    }

    console.log("All JavaScript monitoring tests passed.");
}

if (require.main === module) {
    (async () => {
        try {
            await runTests();
            await main();
        } catch (error) {
            console.error(error.stack || error.message);
            process.exitCode = 1;
        }
    })();
}

module.exports = {
    Metric,
    AlertRule,
    TimeSeriesStore,
    AnomalyDetector,
    AlertManager,
    MonitoringEngine,
    Severity,
    AlertState,
    IncidentState
};
