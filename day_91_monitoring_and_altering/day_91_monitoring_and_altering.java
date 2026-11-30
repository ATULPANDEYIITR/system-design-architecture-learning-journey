import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.Deque;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.BiPredicate;
import java.util.stream.Collectors;

/*
 * Enterprise Monitoring and Alerting System
 *
 * Java 17
 * No external dependencies.
 *
 * Architecture:
 * Metric ingestion -> Time-series storage -> Rule evaluation
 * -> Alert management -> Incident management -> Dashboard.
 */

public class MonitoringSystem {

    enum Severity {
        INFO,
        WARNING,
        CRITICAL
    }

    enum AlertStatus {
        FIRING,
        RESOLVED
    }

    enum IncidentStatus {
        OPEN,
        ACKNOWLEDGED,
        INVESTIGATING,
        RESOLVED
    }

    enum Operator {
        GREATER_THAN((a, b) -> a > b),
        GREATER_OR_EQUAL((a, b) -> a >= b),
        LESS_THAN((a, b) -> a < b),
        LESS_OR_EQUAL((a, b) -> a <= b),
        EQUAL((a, b) -> Double.compare(a, b) == 0);

        private final BiPredicate<Double, Double> predicate;

        Operator(BiPredicate<Double, Double> predicate) {
            this.predicate = predicate;
        }

        public boolean test(double value, double threshold) {
            return predicate.test(value, threshold);
        }
    }

    record Metric(
        String name,
        double value,
        String unit,
        String source,
        Instant timestamp,
        Map<String, String> tags
    ) {
        Metric {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException("Metric name is required");
            }

            if (!Double.isFinite(value)) {
                throw new IllegalArgumentException("Metric must be finite");
            }

            if (unit == null || unit.isBlank()) {
                throw new IllegalArgumentException("Metric unit is required");
            }

            if (source == null || source.isBlank()) {
                throw new IllegalArgumentException("Metric source is required");
            }

            Objects.requireNonNull(timestamp, "Timestamp is required");

            tags = Map.copyOf(tags == null ? Map.of() : tags);
        }

        static Metric create(
            String name,
            double value,
            String unit,
            String source
        ) {
            return new Metric(
                name,
                value,
                unit,
                source,
                Instant.now(),
                Map.of("environment", "production")
            );
        }
    }

    record AlertRule(
        String id,
        String metricName,
        Operator operator,
        double threshold,
        Severity severity,
        int requiredSamples,
        boolean enabled,
        String description
    ) {
        AlertRule {
            if (id == null || id.isBlank()) {
                throw new IllegalArgumentException("Rule ID is required");
            }

            if (metricName == null || metricName.isBlank()) {
                throw new IllegalArgumentException("Metric is required");
            }

            Objects.requireNonNull(operator);
            Objects.requireNonNull(severity);

            if (!Double.isFinite(threshold)) {
                throw new IllegalArgumentException("Invalid threshold");
            }

            if (requiredSamples < 1) {
                throw new IllegalArgumentException("Invalid sample duration");
            }
        }

        boolean evaluate(double value) {
            return operator.test(value, threshold);
        }
    }

    static final class Alert {
        private final String id;
        private final String ruleId;
        private final String metricName;
        private final double threshold;
        private final Severity severity;

        private double currentValue;
        private AlertStatus status;
        private final Instant createdAt;
        private Instant updatedAt;

        Alert(AlertRule rule, Metric metric) {
            this.id = UUID.randomUUID().toString();
            this.ruleId = rule.id();
            this.metricName = metric.name();
            this.threshold = rule.threshold();
            this.severity = rule.severity();
            this.currentValue = metric.value();
            this.status = AlertStatus.FIRING;
            this.createdAt = metric.timestamp();
            this.updatedAt = metric.timestamp();
        }

        void update(double value, Instant timestamp) {
            currentValue = value;
            updatedAt = timestamp;
        }

        void resolve() {
            status = AlertStatus.RESOLVED;
            updatedAt = Instant.now();
        }

        String id() { return id; }
        String ruleId() { return ruleId; }
        String metricName() { return metricName; }
        double currentValue() { return currentValue; }
        double threshold() { return threshold; }
        Severity severity() { return severity; }
        AlertStatus status() { return status; }
        Instant createdAt() { return createdAt; }
        Instant updatedAt() { return updatedAt; }
    }

    static final class Incident {
        private final String id = UUID.randomUUID().toString();
        private final String title;
        private final Severity severity;
        private final Set<String> alertIds = new HashSet<>();

        private IncidentStatus status = IncidentStatus.OPEN;
        private String assignedTo;
        private String resolution;
        private final Instant createdAt = Instant.now();
        private Instant updatedAt = createdAt;

        Incident(String title, Severity severity) {
            this.title = title;
            this.severity = severity;
        }

        void addAlert(String alertId) {
            alertIds.add(alertId);
            updatedAt = Instant.now();
        }

        void acknowledge(String operator) {
            if (status == IncidentStatus.RESOLVED) {
                throw new IllegalStateException(
                    "Resolved incident cannot be acknowledged"
                );
            }

            if (operator == null || operator.isBlank()) {
                throw new IllegalArgumentException("Operator is required");
            }

            assignedTo = operator;
            status = IncidentStatus.ACKNOWLEDGED;
            updatedAt = Instant.now();
        }

        void investigate() {
            if (status != IncidentStatus.OPEN &&
                status != IncidentStatus.ACKNOWLEDGED) {
                throw new IllegalStateException(
                    "Invalid investigation transition"
                );
            }

            status = IncidentStatus.INVESTIGATING;
            updatedAt = Instant.now();
        }

        void resolve(String details) {
            if (details == null || details.isBlank()) {
                throw new IllegalArgumentException(
                    "Resolution details are required"
                );
            }

            resolution = details;
            status = IncidentStatus.RESOLVED;
            updatedAt = Instant.now();
        }

        String id() { return id; }
        String title() { return title; }
        Severity severity() { return severity; }
        Set<String> alertIds() { return Set.copyOf(alertIds); }
        IncidentStatus status() { return status; }
        String assignedTo() { return assignedTo; }
        String resolution() { return resolution; }
        Instant createdAt() { return createdAt; }
        Instant updatedAt() { return updatedAt; }
    }

    static class TimeSeriesStore {
        private final int capacity;
        private final Map<String, Deque<Metric>> series = new HashMap<>();

        TimeSeriesStore(int capacity) {
            if (capacity < 1) {
                throw new IllegalArgumentException("Invalid capacity");
            }

            this.capacity = capacity;
        }

        void append(Metric metric) {
            Deque<Metric> samples = series.computeIfAbsent(
                metric.name(),
                key -> new ArrayDeque<>()
            );

            samples.addLast(metric);

            if (samples.size() > capacity) {
                samples.removeFirst();
            }
        }

        Optional<Metric> latest(String name) {
            Deque<Metric> samples = series.get(name);

            if (samples == null || samples.isEmpty()) {
                return Optional.empty();
            }

            return Optional.of(samples.getLast());
        }

        List<Metric> recent(String name) {
            Deque<Metric> samples = series.get(name);

            return samples == null
                ? List.of()
                : List.copyOf(samples);
        }

        Collection<String> names() {
            return List.copyOf(series.keySet());
        }

        Map<String, Double> statistics(String name) {
            List<Double> values = recent(name).stream()
                .map(Metric::value)
                .toList();

            if (values.isEmpty()) {
                return Map.of();
            }

            double average = values.stream()
                .mapToDouble(Double::doubleValue)
                .average()
                .orElse(0);

            return Map.of(
                "minimum", values.stream()
                    .mapToDouble(Double::doubleValue).min().orElse(0),
                "maximum", values.stream()
                    .mapToDouble(Double::doubleValue).max().orElse(0),
                "average", average,
                "count", (double) values.size()
            );
        }
    }

    static class RuleEvaluator {
        private final Map<String, AlertRule> rules = new LinkedHashMap<>();
        private final Map<String, Deque<Boolean>> histories = new HashMap<>();

        RuleEvaluator(List<AlertRule> configuredRules) {
            for (AlertRule rule : configuredRules) {
                if (rules.putIfAbsent(rule.id(), rule) != null) {
                    throw new IllegalArgumentException(
                        "Duplicate rule: " + rule.id()
                    );
                }
            }
        }

        List<AlertRule> evaluate(Metric metric) {
            List<AlertRule> triggered = new ArrayList<>();

            for (AlertRule rule : rules.values()) {
                if (!rule.enabled() ||
                    !rule.metricName().equals(metric.name())) {
                    continue;
                }

                Deque<Boolean> history = histories.computeIfAbsent(
                    rule.id(),
                    key -> new ArrayDeque<>()
                );

                history.addLast(rule.evaluate(metric.value()));

                while (history.size() > rule.requiredSamples()) {
                    history.removeFirst();
                }

                boolean sustained =
                    history.size() == rule.requiredSamples()
                    && history.stream().allMatch(Boolean::booleanValue);

                if (sustained) {
                    triggered.add(rule);
                }
            }

            return triggered;
        }

        Collection<AlertRule> rules() {
            return List.copyOf(rules.values());
        }
    }

    static class AnomalyDetector {
        private final int window;
        private final double zThreshold;
        private final Map<String, Deque<Double>> history = new HashMap<>();

        AnomalyDetector(int window, double zThreshold) {
            if (window < 3 || zThreshold <= 0) {
                throw new IllegalArgumentException(
                    "Invalid anomaly detector configuration"
                );
            }

            this.window = window;
            this.zThreshold = zThreshold;
        }

        boolean observe(Metric metric) {
            Deque<Double> values = history.computeIfAbsent(
                metric.name(),
                key -> new ArrayDeque<>()
            );

            if (values.size() < 3) {
                values.addLast(metric.value());
                return false;
            }

            double mean = values.stream()
                .mapToDouble(Double::doubleValue)
                .average()
                .orElse(0);

            double variance = values.stream()
                .mapToDouble(value -> Math.pow(value - mean, 2))
                .average()
                .orElse(0);

            double deviation = Math.sqrt(variance);

            boolean anomaly = deviation > 0 &&
                Math.abs(metric.value() - mean) / deviation > zThreshold;

            values.addLast(metric.value());

            while (values.size() > window) {
                values.removeFirst();
            }

            return anomaly;
        }
    }

    static class AlertManager {
        private final Map<String, Alert> alerts = new LinkedHashMap<>();
        private final Map<String, Incident> incidents = new LinkedHashMap<>();
        private final Map<String, String> activeRuleAlerts = new HashMap<>();

        private Optional<Incident> findActiveIncident(Severity severity) {
            return incidents.values().stream()
                .filter(incident ->
                    incident.status() != IncidentStatus.RESOLVED
                    && incident.severity() == severity
                )
                .findFirst();
        }

        Alert trigger(AlertRule rule, Metric metric) {
            String existingId = activeRuleAlerts.get(rule.id());

            if (existingId != null) {
                Alert existing = alerts.get(existingId);
                existing.update(metric.value(), metric.timestamp());
                return existing;
            }

            Alert alert = new Alert(rule, metric);
            alerts.put(alert.id(), alert);
            activeRuleAlerts.put(rule.id(), alert.id());

            Incident incident = findActiveIncident(rule.severity())
                .orElseGet(() -> {
                    Incident created = new Incident(
                        rule.severity() + ": " + rule.id(),
                        rule.severity()
                    );

                    incidents.put(created.id(), created);
                    return created;
                });

            incident.addAlert(alert.id());

            return alert;
        }

        void recover(String ruleId) {
            String alertId = activeRuleAlerts.remove(ruleId);

            if (alertId == null) {
                return;
            }

            Alert alert = alerts.get(alertId);
            alert.resolve();

            incidents.values().stream()
                .filter(incident -> incident.alertIds().contains(alertId))
                .forEach(incident -> {
                    boolean active = incident.alertIds().stream()
                        .map(alerts::get)
                        .anyMatch(item -> item.status() == AlertStatus.FIRING);

                    if (!active) {
                        incident.resolve(
                            "All associated alerts have recovered"
                        );
                    }
                });
        }

        void acknowledge(String incidentId, String operator) {
            getIncident(incidentId).acknowledge(operator);
        }

        void investigate(String incidentId) {
            getIncident(incidentId).investigate();
        }

        private Incident getIncident(String id) {
            Incident incident = incidents.get(id);

            if (incident == null) {
                throw new IllegalArgumentException("Incident not found");
            }

            return incident;
        }

        int activeAlertCount() {
            return (int) alerts.values().stream()
                .filter(alert -> alert.status() == AlertStatus.FIRING)
                .count();
        }

        Collection<Alert> alerts() {
            return List.copyOf(alerts.values());
        }

        Collection<Incident> incidents() {
            return List.copyOf(incidents.values());
        }
    }

    static class MonitoringService {
        private final TimeSeriesStore store;
        private final RuleEvaluator evaluator;
        private final AnomalyDetector detector;
        private final AlertManager alertManager;

        MonitoringService(List<AlertRule> rules, int capacity) {
            store = new TimeSeriesStore(capacity);
            evaluator = new RuleEvaluator(rules);
            detector = new AnomalyDetector(10, 2.5);
            alertManager = new AlertManager();
        }

        synchronized void ingest(Metric metric) {
            store.append(metric);

            List<AlertRule> triggered = evaluator.evaluate(metric);

            Set<String> triggeredIds = triggered.stream()
                .map(AlertRule::id)
                .collect(Collectors.toSet());

            for (AlertRule rule : triggered) {
                Alert alert = alertManager.trigger(rule, metric);

                System.out.printf(
                    "ALERT [%s] %s = %.2f; threshold = %.2f%n",
                    alert.severity(),
                    alert.metricName(),
                    alert.currentValue(),
                    alert.threshold()
                );
            }

            // A condition that is no longer sustained recovers its alert.
            for (AlertRule rule : evaluator.rules()) {
                if (rule.enabled() &&
                    rule.metricName().equals(metric.name()) &&
                    !triggeredIds.contains(rule.id())) {
                    alertManager.recover(rule.id());
                }
            }

            if (detector.observe(metric)) {
                System.out.printf(
                    "ANOMALY: %s = %.2f from %s%n",
                    metric.name(),
                    metric.value(),
                    metric.source()
                );
            }
        }

        Map<String, Object> dashboard() {
            Map<String, Object> result = new LinkedHashMap<>();
            Map<String, Object> metrics = new LinkedHashMap<>();

            for (String name : store.names()) {
                metrics.put(name, Map.of(
                    "latest", store.latest(name).orElseThrow().value(),
                    "statistics", store.statistics(name)
                ));
            }

            List<Map<String, Object>> incidentRows =
                alertManager.incidents().stream()
                    .sorted(Comparator.comparing(Incident::createdAt))
                    .map(incident -> Map.<String, Object>of(
                        "id", incident.id(),
                        "title", incident.title(),
                        "severity", incident.severity().name(),
                        "state", incident.status().name(),
                        "alerts", incident.alertIds().size()
                    ))
                    .toList();

            result.put("generatedAt", Instant.now().toString());
            result.put("metrics", metrics);
            result.put("activeAlerts", alertManager.activeAlertCount());
            result.put("incidents", incidentRows);

            return result;
        }

        AlertManager alertManager() {
            return alertManager;
        }
    }

    private static List<AlertRule> configureRules() {
        return List.of(
            new AlertRule(
                "cpu-high",
                "cpu_usage",
                Operator.GREATER_THAN,
                85,
                Severity.CRITICAL,
                2,
                true,
                "Sustained high CPU utilization"
            ),
            new AlertRule(
                "memory-high",
                "memory_usage",
                Operator.GREATER_THAN,
                90,
                Severity.WARNING,
                2,
                true,
                "Sustained high memory utilization"
            ),
            new AlertRule(
                "latency-high",
                "api_latency",
                Operator.GREATER_THAN,
                500,
                Severity.CRITICAL,
                2,
                true,
                "Excessive API response latency"
            )
        );
    }

    private static void runTests() {
        Metric valid = Metric.create(
            "cpu_usage", 90, "%", "test-host"
        );

        if (valid.value() != 90) {
            throw new AssertionError("Metric validation failed");
        }

        AlertRule rule = new AlertRule(
            "test-rule",
            "cpu_usage",
            Operator.GREATER_THAN,
            80,
            Severity.CRITICAL,
            2,
            true,
            "Test threshold"
        );

        MonitoringService service = new MonitoringService(
            List.of(rule), 100
        );

        service.ingest(Metric.create(
            "cpu_usage", 90, "%", "test-host"
        ));

        service.ingest(Metric.create(
            "cpu_usage", 95, "%", "test-host"
        ));

        if (service.alertManager().activeAlertCount() != 1) {
            throw new AssertionError("Alert creation failed");
        }

        service.ingest(Metric.create(
            "cpu_usage", 40, "%", "test-host"
        ));

        if (service.alertManager().activeAlertCount() != 0) {
            throw new AssertionError("Alert recovery failed");
        }

        try {
            new Metric(
                "cpu",
                Double.NaN,
                "%",
                "test-host",
                Instant.now(),
                Map.of()
            );

            throw new AssertionError("NaN should be rejected");
        } catch (IllegalArgumentException expected) {
            // Expected validation failure.
        }

        System.out.println("All Java monitoring tests passed.");
    }

    public static void main(String[] args) {
        try {
            runTests();

            MonitoringService service = new MonitoringService(
                configureRules(),
                1000
            );

            List<Metric> observations = List.of(
                Metric.create("cpu_usage", 40, "%", "server-01"),
                Metric.create("memory_usage", 50, "%", "server-01"),
                Metric.create("api_latency", 100, "ms", "gateway-01"),
                Metric.create("cpu_usage", 90, "%", "server-01"),
                Metric.create("cpu_usage", 94, "%", "server-01"),
                Metric.create("memory_usage", 95, "%", "server-01"),
                Metric.create("memory_usage", 96, "%", "server-01"),
                Metric.create("api_latency", 650, "ms", "gateway-01"),
                Metric.create("api_latency", 700, "ms", "gateway-01"),
                Metric.create("cpu_usage", 55, "%", "server-01"),
                Metric.create("memory_usage", 60, "%", "server-01"),
                Metric.create("api_latency", 150, "ms", "gateway-01")
            );

            observations.forEach(service::ingest);

            System.out.println("\nENTERPRISE MONITORING DASHBOARD");

            service.dashboard().forEach((key, value) ->
                System.out.println(key + ": " + value)
            );

            service.alertManager().incidents().stream()
                .filter(incident ->
                    incident.status() == IncidentStatus.OPEN
                )
                .findFirst()
                .ifPresent(incident -> {
                    service.alertManager().acknowledge(
                        incident.id(),
                        "operations-team"
                    );

                    service.alertManager().investigate(incident.id());
                });

            System.out.println("\nIncident workflow processed.");

        } catch (Exception exception) {
            System.err.println(
                "Monitoring system failure: " + exception.getMessage()
            );

            exception.printStackTrace();
            System.exit(1);
        }
    }
}
