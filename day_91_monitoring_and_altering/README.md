# Monitoring and Alerting System

## 1. System Domain

Monitoring and alerting is the process of collecting operational measurements, evaluating system health, detecting abnormal behavior, notifying responsible personnel, and managing incidents until service recovery.

The implementation models a production environment containing application servers, API gateways, infrastructure resources, monitoring rules, and operational personnel.

The system focuses on three connected capabilities:

- **Monitoring:** Continuous collection and examination of operational metrics.
- **Dashboards:** Structured presentation of current measurements, historical statistics, alerts, and incidents.
- **Alerting:** Detection of conditions that require operational attention.

Incident detection connects these capabilities to an operational response process.

## 2. Architecture

The five implementations use the following logical architecture:

    Monitoring Sources
           |
           v
      Metric Ingestion
           |
           v
      Metric Validation
           |
           v
      Time-Series Storage
           |
           v
      Threshold Evaluation
           |
           +----------> Anomaly Detection
           |
           v
       Alert Manager
           |
           v
      Incident Manager
           |
           v
       Dashboards
           |
           v
      Operational Response

Each stage has a distinct responsibility.

| Component | Responsibility |
|---|---|
| Monitoring source | Produces operational measurements |
| Metric ingestion | Receives and validates measurements |
| Time-series storage | Maintains observations over time |
| Threshold evaluator | Tests measurements against configured conditions |
| Anomaly detector | Identifies unusual statistical behavior |
| Alert manager | Creates, updates, and recovers alerts |
| Incident manager | Coordinates operational investigations |
| Dashboard | Presents system health and operational state |

The implementations are simulations using local storage. A distributed production deployment would require durable time-series storage, authenticated ingestion, message delivery, and coordinated processing.

## 3. Monitoring Fundamentals

### 3.1 Metrics

A metric is a numerical measurement describing an aspect of system behavior.

The implementations use five relevant categories:

| Metric | Unit | Operational meaning |
|---|---|---|
| CPU usage | Percentage | Processor utilization |
| Memory usage | Percentage | Memory consumption |
| API latency | Milliseconds | Request response time |
| Request rate | Requests per second | Incoming application traffic |
| Error rate | Percentage | Failed operations relative to total operations |

The Python, JavaScript, C++17, and Java 17 programs actively demonstrate CPU utilization, memory consumption, and API latency.

The PostgreSQL implementation also defines request-rate and error-rate metrics.

### 3.2 Metric Attributes

A measurement contains:

- Metric name
- Numeric value
- Measurement unit
- Source identifier
- Observation timestamp
- Optional metadata or tags

For example, a CPU measurement can be associated with a particular application server and production environment.

Metric metadata allows measurements to be separated by infrastructure component, service, environment, or operational region.

### 3.3 Metric Types

Two important metric types are:

**Gauge**

A gauge represents a value that can increase or decrease.

Examples include CPU utilization, memory usage, and active connections.

**Counter**

A counter represents a cumulative quantity that generally increases over time.

Examples include total requests and total failed requests.

A counter's rate of change is often more operationally useful than its absolute value.

For example:

    Request rate = Change in total requests / Time interval

Counter resets must be handled when calculating rates.

## 4. Metric Ingestion and Validation

Metric ingestion is the entry point into the monitoring system.

The implementations validate measurements before storing or evaluating them.

Validation includes:

- Required metric names.
- Valid source identifiers.
- Finite numeric values.
- Valid timestamps.
- Supported units.
- Positive storage capacity.
- Valid metadata structures.

NaN and infinite values are rejected because they can corrupt threshold comparisons and statistical calculations.

### 4.1 Time-Series Storage

A time series is an ordered collection of observations associated with a metric.

The Python implementation uses `deque` to maintain bounded observation histories.

The JavaScript implementation uses arrays grouped in a `Map`.

The C++ implementation uses `unordered_map` and `deque`.

The Java implementation uses `HashMap` and `ArrayDeque`.

The PostgreSQL implementation stores observations in the `monitoring_metrics` table.

Bounded in-memory storage prevents unlimited memory consumption. It also means older observations are discarded when the configured capacity is reached.

### 4.2 Storage Trade-offs

| Storage design | Advantage | Limitation |
|---|---|---|
| Bounded deque | Efficient recent-history management | Limited historical retention |
| In-memory map | Fast metric lookup | Data disappears after process termination |
| Relational table | Constraints and structured queries | Requires indexing and retention management |
| Time-series database | Efficient large-scale time-series workloads | Requires additional infrastructure |

The SQL implementation indexes metric identifiers, source identifiers, and observation timestamps.

A production deployment should also introduce partitioning, retention policies, archival, and appropriate query limits.

## 5. Dashboards

A monitoring dashboard presents operational information in a form that supports rapid interpretation.

The implementations generate dashboard data containing:

- Latest metric values.
- Minimum observed values.
- Maximum observed values.
- Average measurements.
- Active alert counts.
- Incident counts.
- Incident severity.
- Incident status.
- Assignment information.

### 5.1 Dashboard Widget Types

The PostgreSQL schema supports six widget categories.

| Widget | Purpose |
|---|---|
| LINE_CHART | Displays changes over time |
| BAR_CHART | Compares measurements |
| GAUGE | Displays a value against a defined range |
| STAT_CARD | Displays a key numerical measurement |
| ALERT_TABLE | Lists active alerts |
| INCIDENT_TABLE | Lists operational incidents |

A useful infrastructure dashboard should distinguish current system health from historical behavior.

For example, a CPU gauge can indicate current utilization, while a time-series chart reveals whether the utilization is increasing, decreasing, or fluctuating.

### 5.2 Statistical Aggregation

The implementations calculate minimum, maximum, average, and observation counts.

The SQL reporting query also calculates the 95th percentile.

The p95 value identifies the measurement below which approximately 95 percent of observations fall.

For API latency, p95 is often more informative than the average because a small proportion of slow requests can significantly affect application experience.

Dashboards should use consistent units, timestamp ranges, and aggregation intervals.

### 5.3 Dashboard Design Considerations

A dashboard should distinguish:

- Current measurements from historical measurements.
- Healthy services from degraded services.
- Warning conditions from critical conditions.
- Individual alerts from correlated incidents.
- Missing measurements from zero-valued measurements.

A missing measurement must not automatically be interpreted as a healthy service.

## 6. Threshold-Based Alerting

A threshold is a configured boundary used to evaluate whether a measurement represents an undesirable condition.

The implementations support five comparison operators.

| Operator | Meaning | Example |
|---|---|---|
| GT | Greater than | CPU greater than 85% |
| GTE | Greater than or equal | Memory at least 90% |
| LT | Less than | Available disk space below a minimum |
| LTE | Less than or equal | Battery level at most 10% |
| EQ | Equal to | A monitored state equals a defined value |

A rule includes:

- Rule identifier.
- Associated metric.
- Comparison operator.
- Threshold.
- Severity.
- Required consecutive samples.
- Enabled or disabled state.
- Description.

### 6.1 Sustained Threshold Violations

A single measurement exceeding a threshold does not necessarily indicate a persistent incident.

The implementations support consecutive-sample evaluation.

For example, the CPU rule requires two consecutive measurements greater than 85%.

    Measurement 1: 40%    Normal
    Measurement 2: 90%    Breach
    Measurement 3: 94%    Alert triggered
    Measurement 4: 55%    Recovery

This reduces alerts caused by temporary fluctuations.

The sample-count method is not equivalent to a duration-based window.

If measurements arrive irregularly, two consecutive samples could be separated by a substantial period.

Production monitoring systems should support time-window evaluation and missing-data policies.

### 6.2 Alert Severity

The implementations define three severity levels.

| Severity | Meaning |
|---|---|
| INFO | Informational operational condition |
| WARNING | Potential degradation requiring attention |
| CRITICAL | Serious condition requiring urgent investigation |

Severity should reflect operational impact, not simply the numerical size of a metric.

## 7. Anomaly Detection

Threshold detection and anomaly detection solve different problems.

Threshold detection evaluates predefined limits.

Anomaly detection identifies observations that differ substantially from historical behavior.

The Python, JavaScript, C++17, and Java implementations use a rolling statistical detector based on the z-score.

The calculation is:

    z = (Current Value - Historical Mean) / Historical Standard Deviation

An observation is classified as anomalous when its absolute z-score exceeds the configured threshold.

The examples use a threshold of 2.5.

### 7.1 Rolling Window

A rolling window maintains a limited number of historical observations.

The detector initially collects three observations before calculating statistical deviations.

Subsequent observations are compared against the historical window.

This provides a simple baseline for identifying unusual behavior.

### 7.2 Limitations

Statistical anomaly detection has important limitations:

- Constant measurements produce zero standard deviation.
- Seasonal behavior can be incorrectly classified.
- Rapid workload changes can affect historical baselines.
- Outliers can influence subsequent averages.
- Small sample counts produce unreliable statistical conclusions.
- Correlated metrics are not considered.

The implemented detector is educational and does not provide production-grade forecasting or multivariate anomaly detection.

More advanced systems can use seasonal decomposition, exponentially weighted moving averages, adaptive baselines, and multivariate statistical methods.

Anomaly detection should complement operational thresholds rather than automatically replace them.

## 8. Alert Management

An alert represents a specific rule violation associated with a metric and monitoring source.

Its lifecycle is:

    Normal Condition
          |
          v
    Threshold Violation
          |
          v
      Alert Created
          |
          v
      Alert Firing
          |
          v
     Condition Recovery
          |
          v
      Alert Resolved

The implementations prevent repeated creation of an alert for an already active rule.

When the same rule remains violated, the existing alert is updated with the latest measurement.

When the condition recovers, the alert transitions to `RESOLVED`.

This behavior reduces duplicate alerts and provides a stable reference for operational investigation.

### 8.1 Alert Deduplication

The Python implementation maintains an active-rule mapping.

JavaScript uses a `Map` to associate rule identifiers with active alerts.

C++ uses `unordered_map`.

Java uses `HashMap`.

PostgreSQL enforces one active alert per rule and source through a partial unique index.

The database constraint provides an additional integrity mechanism beyond application-level checks.

### 8.2 Alert Correlation

Multiple alerts can indicate a common underlying operational problem.

For example:

- High CPU utilization.
- High API latency.
- High application error rate.

These conditions may be related to the same service degradation.

The implementations demonstrate incident grouping based on severity.

This is a simplified correlation strategy. Production systems should correlate using service dependencies, source identifiers, time windows, topology, and root-cause relationships.

## 9. Incident Detection and Management

An incident represents an operational problem requiring investigation or coordinated response.

An alert and an incident are not interchangeable.

| Alert | Incident |
|---|---|
| Represents a detected condition | Represents an operational problem |
| Associated with a monitoring rule | Can contain multiple alerts |
| Can automatically recover | Requires operational lifecycle management |
| Describes a specific threshold violation | Describes a broader service or infrastructure issue |

The implementations support four incident states.

### 9.1 OPEN

An incident is created when an operational condition generates an alert.

### 9.2 ACKNOWLEDGED

An authorized operator accepts responsibility for investigating the incident.

### 9.3 INVESTIGATING

The incident is actively being examined.

### 9.4 RESOLVED

The operational issue has been resolved and documented.

The state transition model is:

    OPEN
      |
      v
    ACKNOWLEDGED
      |
      v
    INVESTIGATING
      |
      v
    RESOLVED

The examples also permit an incident to move directly from OPEN to INVESTIGATING.

Invalid transitions, such as acknowledging a resolved incident, are rejected.

### 9.5 Incident Assignment

The Python, JavaScript, C++, and Java implementations maintain operator assignment information.

The PostgreSQL implementation introduces user roles:

- VIEWER
- OPERATOR
- ENGINEER
- ADMIN

The SQL eligibility query identifies active users with operational roles.

A production system must enforce authorization at the service or database access layer rather than relying exclusively on a role-selection query.

## 10. Python Implementation

The Python program emphasizes domain modeling and operational simulation.

### Main components

| Component | Implementation responsibility |
|---|---|
| Metric | Validated measurement |
| AlertRule | Threshold configuration |
| MetricStore | Bounded time-series storage |
| ThresholdEvaluator | Consecutive-sample evaluation |
| AnomalyDetector | Statistical deviation detection |
| IncidentManager | Alert and incident lifecycle |
| MonitoringSystem | Coordinates monitoring operations |

### Important mechanisms

**Dataclasses**

Metric, AlertRule, Alert, and Incident represent structured domain objects.

**Enums**

Severity, AlertState, and IncidentState restrict the available operational states.

**Dictionaries and sets**

These provide fast identification of active rules, alerts, and associated incidents.

**Deque**

The metric store and threshold history maintain bounded observations.

**Exceptions**

Invalid values, invalid state transitions, and missing incident identifiers produce explicit failures.

**JSON export**

The dashboard can be exported to `monitoring_dashboard.json`.

### Execution

The script runs its assertions and then executes the monitoring scenario.

It uses only Python standard-library modules.

## 11. JavaScript Implementation

The JavaScript program provides an event-driven monitoring architecture.

### Main components

- Metric
- AlertRule
- TimeSeriesStore
- AnomalyDetector
- AlertManager
- MonitoringEngine

### Event-driven processing

The monitoring engine extends Node.js `EventEmitter`.

It emits events for:

| Event | Meaning |
|---|---|
| metric | A measurement has been ingested |
| alert | A new alert has been created |
| recovery | An alert has recovered |
| anomaly | An unusual observation has been detected |

This design separates metric processing from operational event consumers.

Other application components can subscribe to events without changing the threshold evaluator.

### Asynchronous operations

The ingestion workflow uses asynchronous functions.

Dashboard export uses Node.js filesystem promises.

The example includes a processing guard to prevent overlapping ingestion operations within the same engine instance.

This is not a distributed concurrency control mechanism.

Production systems should use durable queues, idempotency keys, transactional storage, and appropriate concurrency management.

### Execution

The program can run directly using Node.js.

It uses no npm dependencies.

## 12. C++17 Implementation

The C++ implementation emphasizes efficient data structures, explicit state management, and a governance-oriented monitoring engine.

### Main components

| Component | Responsibility |
|---|---|
| MetricStore | Bounded measurement storage |
| RuleEvaluator | Threshold evaluation |
| IncidentManager | Alert and incident coordination |
| AnomalyDetector | Rolling statistical analysis |
| MonitoringEngine | Operational processing and dashboard generation |

### Data structures

**unordered_map**

Provides average constant-time lookup for metric histories and active rule associations.

**deque**

Supports efficient insertion and removal at opposite ends.

**map**

Provides ordered alert and incident records.

**set**

Maintains unique incident-to-alert relationships.

**optional**

Represents measurements that may not exist.

### Error handling

The implementation uses standard exceptions for invalid metric values, unsupported operators, missing incidents, and invalid workflow transitions.

It is compiled using the C++17 standard and requires no external libraries.

## 13. Java 17 Implementation

The Java program emphasizes enterprise domain modeling and explicit service responsibilities.

### Domain types

Java records represent immutable metric observations and threshold rules.

Enums model severity, comparison operators, and lifecycle states.

The Alert and Incident classes manage mutable operational state through controlled methods.

### Service architecture

| Service | Responsibility |
|---|---|
| TimeSeriesStore | Measurement storage |
| RuleEvaluator | Threshold processing |
| AnomalyDetector | Statistical detection |
| AlertManager | Alert creation and recovery |
| MonitoringService | Coordinates ingestion and monitoring |

### Enterprise-oriented design decisions

- Records provide immutable input data.
- `Map` provides indexed operational state.
- `Deque` maintains bounded sample histories.
- Streams support reporting and filtering.
- Custom validation protects domain boundaries.
- Synchronized ingestion protects the local service from concurrent method execution.

The implementation is an in-process simulation rather than a distributed enterprise service.

A production implementation would require persistent storage, authentication, authorization, distributed locking or idempotent processing, and durable event delivery.

## 14. PostgreSQL Database Architecture

The SQL implementation provides a relational foundation for a monitoring platform.

The `monitoring` schema separates operational monitoring data from unrelated database objects.

### 14.1 Relational Model

The principal relationships are:

    monitoring_sources
           |
           v
    monitoring_metrics
           |
           v
    metric_definitions
           |
           v
       alert_rules
           |
           v
         alerts
           |
           v
       incidents
           |
           v
     incident_events

Additional entities support users, automated checks, dashboards, and dashboard widgets.

### 14.2 Main Tables

| Table | Purpose |
|---|---|
| monitoring_sources | Registered monitoring systems |
| metric_definitions | Metric metadata and units |
| monitoring_metrics | Time-stamped observations |
| monitoring_users | Operational user identities |
| alert_rules | Configured threshold policies |
| alerts | Generated alert records |
| incidents | Operational incident records |
| incident_events | Incident lifecycle audit history |
| status_checks | Automated health-check results |
| dashboards | Dashboard configuration |
| dashboard_widgets | Dashboard component configuration |

### 14.3 Constraints

The schema uses:

- Primary keys for entity identity.
- Foreign keys for referential integrity.
- Unique constraints for source, metric, user, and dashboard identifiers.
- Check constraints for valid states and numeric values.
- Partial unique indexes for active alert deduplication.

The constraints prevent many invalid database states even when data is inserted outside the application service.

### 14.4 Functions and Procedures

`evaluate_threshold` evaluates a measurement against a configured comparison operator.

`ingest_metric` validates and inserts an observation.

`evaluate_alert_rules` evaluates sustained violations, creates or updates alerts, associates incidents, and processes recovery.

These procedures demonstrate database-side operational processing.

### 14.5 Triggers

The `incident_state_audit` trigger records lifecycle changes in `incident_events`.

This preserves an operational event history whenever an incident is created or its state changes.

### 14.6 Views

The schema creates three reporting views.

| View | Contents |
|---|---|
| latest_metric_dashboard | Latest measurement for each metric and source |
| active_alert_dashboard | Active alerts and related incident information |
| incident_dashboard | Incident state, assignments, and alert counts |

These views simplify frequently used reporting queries.

## 15. Operational Queries and Reporting

The SQL script includes examples of:

- Latest metric retrieval.
- Active alert retrieval.
- Incident queue reporting.
- Time-series aggregation.
- Minimum and maximum calculations.
- Average and p95 calculations.
- Threshold validation.
- Production health-check analysis.
- Incident duration reporting.
- Operational assignment eligibility.
- Dashboard health aggregation.
- Incident resolution eligibility.

### 15.1 CTE-Based Dashboard Health

The dashboard health query uses a common table expression named `metric_health`.

It calculates the latest available observation for each monitored source and metric, evaluates the applicable rule, and aggregates breached conditions.

This separates row-level evaluation from source-level reporting.

### 15.2 Transaction Handling

The SQL script creates its schema and sample environment inside a transaction.

The incident resolution example uses row locking and an eligibility condition to prevent resolution while associated alerts remain active.

For high-volume concurrent processing, production implementations should carefully define transaction isolation, locking order, retry behavior, and deadlock handling.

## 16. Monitoring Rules and Operational Policies

Thresholds must be configured according to the behavior and service requirements of the monitored system.

The demonstration uses:

| Rule | Threshold | Required consecutive samples | Severity |
|---|---:|---:|---|
| High CPU | Above 85% | 2 | CRITICAL |
| High memory | Above 90% | 2 | WARNING |
| High API latency | Above 500 ms | 2 | CRITICAL |
| High error rate | Above 5% | 3 | CRITICAL |

These values are demonstration policies, not universal operational limits.

A production threshold should consider:

- Normal workload.
- Service capacity.
- Historical behavior.
- Traffic variation.
- Dependency behavior.
- Service-level objectives.
- Business impact.

## 17. Alerting Quality and False Positives

A monitoring system must balance detection speed with alert quality.

An excessively sensitive configuration creates unnecessary notifications.

An excessively permissive configuration can delay the detection of serious failures.

Important techniques include:

**Consecutive-sample evaluation**

Requires repeated threshold violations before triggering an alert.

**Hysteresis**

Uses separate activation and recovery thresholds to prevent rapid state changes around a single boundary.

**Cooldown periods**

Prevent repeated notifications within a configured interval.

**Alert grouping**

Combines related alerts into a single operational notification.

**Silencing**

Temporarily suppresses notifications during authorized maintenance periods.

**Missing-data detection**

Identifies sources that stop sending observations.

The implementations demonstrate consecutive-sample evaluation, alert deduplication, incident grouping, and recovery. Hysteresis, cooldowns, silencing, and missing-data alerts require additional production policy logic.

## 18. Reliability and Security Considerations

Monitoring infrastructure often receives data from multiple systems and can contain operationally sensitive information.

Important controls include:

- Authenticate metric-producing services.
- Authorize metric ingestion by source.
- Validate metric names and metadata.
- Use encrypted transport.
- Restrict dashboard access according to roles.
- Protect incident assignment and resolution operations.
- Avoid storing credentials in metric tags.
- Limit metric cardinality.
- Apply retention policies.
- Audit administrative changes.
- Protect database credentials.
- Restrict filesystem export paths.
- Prevent unauthorized alert-rule modification.

Metric labels should not contain unbounded or sensitive values such as authentication tokens, passwords, personal identifiers, or complete request payloads.

The Python and JavaScript examples use local JSON export for demonstration. A production dashboard export should apply access control, secure path handling, and appropriate data-redaction policies.

## 19. Performance Considerations

The in-memory implementations maintain bounded histories.

| Operation | Typical complexity |
|---|---|
| Metric insertion | O(1) amortized |
| Latest metric retrieval | O(1) |
| Rule lookup by metric | O(R) in the demonstration evaluators |
| Rule evaluation | O(R) per observation |
| Incident lookup | O(I) in the demonstration correlation logic |
| Dashboard generation | O(M + I + A), excluding statistical history calculations |

Where:

- R represents configured rules.
- M represents monitored metric names.
- I represents incidents.
- A represents alerts.

A production system with thousands of rules should index rules by metric identifier rather than scanning the entire rule collection for every observation.

The PostgreSQL indexes improve recent metric retrieval and incident queue access.

Large time-series deployments should also consider:

- Time-based partitioning.
- Retention and archival.
- Batch ingestion.
- Connection pooling.
- Continuous aggregates.
- Query timeouts.
- Data compression.
- High-cardinality control.

## 20. Important Implementation Limitations

The five implementations intentionally provide a local, executable monitoring model.

They do not implement:

- Distributed metric collection.
- Persistent storage in the four in-memory programs.
- External notification delivery.
- Email, SMS, or paging integrations.
- Distributed alert deduplication.
- Service dependency discovery.
- Advanced root-cause analysis.
- Seasonal anomaly detection.
- Production-grade time-window evaluation.
- Dashboard authentication.
- High-availability failover.

The PostgreSQL implementation supplies relational persistence, but its demonstration evaluator is a basic operational workflow rather than a complete distributed monitoring scheduler.

The JavaScript processing guard and Java synchronized method protect only local application execution. They do not replace distributed coordination.

## 21. Execution and Verification

### Python

Requirements: Python 3.10 or later.

The program executes assertions and then runs the demonstration.

It creates `monitoring_dashboard.json` in the current working directory.

### JavaScript

Requirements: Node.js 18 or later.

The program executes asynchronous tests, processes sample metrics, and exports dashboard data.

### C++17

Requirements: A compiler supporting C++17.

The program uses only the standard library.

### Java 17

Requirements: JDK 17.

The public class is `MonitoringSystem`.

### PostgreSQL

Requirements: PostgreSQL 15 or later.

The script creates the monitoring schema, tables, indexes, functions, procedures, triggers, reporting views, and demonstration records.

The script drops an existing schema named `monitoring` before recreating it. It should therefore be executed only in a database where replacing that schema is acceptable.

## 22. Cross-Language Implementation Comparison

| Capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Metric validation | Yes | Yes | Yes | Yes | Constraints and procedure |
| Time-series storage | Deque | Array and Map | Deque | ArrayDeque | Relational table |
| Threshold evaluation | Yes | Yes | Yes | Yes | Function and procedure |
| Sustained violations | Yes | Yes | Yes | Yes | Latest N samples |
| Anomaly detection | Z-score | Z-score | Z-score | Z-score | Not implemented |
| Alert deduplication | Yes | Yes | Yes | Yes | Partial unique index |
| Incident management | Yes | Yes | Yes | Yes | Tables and procedures |
| Dashboard reporting | JSON | JSON | Console | Structured map | Views and queries |
| Automated audit history | In-memory state | In-memory state | In-memory state | In-memory state | Trigger and event table |
| Persistent metric storage | No | No | No | No | Yes |

## 23. Key Technical Distinctions

Monitoring, dashboards, threshold evaluation, anomaly detection, alerting, and incident management are related but separate mechanisms.

| Concept | Central question |
|---|---|
| Monitoring | What is happening in the system? |
| Metric collection | What measurements have been observed? |
| Dashboard | How can operational conditions be examined? |
| Threshold evaluation | Has a configured condition been violated? |
| Anomaly detection | Is observed behavior statistically unusual? |
| Alerting | Does the detected condition require attention? |
| Incident management | How is the operational problem investigated and resolved? |

A monitoring system becomes operationally useful when these mechanisms work together while preserving their individual responsibilities.

The central design principle implemented across the five source files is the separation of measurement collection, condition evaluation, alert state, incident lifecycle, and operational reporting.
