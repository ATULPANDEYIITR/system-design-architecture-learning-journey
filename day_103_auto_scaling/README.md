# Horizontal Auto Scaling and Elasticity

## 1. Problem Statement

Modern cloud applications experience changing workloads. Application demand may increase during peak hours and decrease during periods of low activity.

Running a fixed number of application instances can create two problems:

- Under-provisioning: Insufficient resources cause increased latency, request failures, and degraded performance.
- Over-provisioning: Unused instances increase infrastructure and operational costs.

Horizontal scaling addresses these problems by increasing or decreasing the number of application instances.

This project implements an automated horizontal scaling decision engine using CPU utilization and queue depth.

The system evaluates workload conditions and recommends one of three actions:

1. SCALE_OUT: Increase the number of application instances.
2. SCALE_IN: Decrease the number of application instances.
3. HOLD: Maintain the existing number of instances.

## 2. Project Objectives

- Implement horizontal scaling.
- Demonstrate elasticity under changing workloads.
- Estimate required application capacity.
- Implement scaling thresholds and hysteresis.
- Enforce minimum and maximum instance limits.
- Prevent excessive scaling through configurable scaling steps.
- Implement scale-in cooldown protection.
- Maintain scaling decision history in PostgreSQL.
- Implement the same scaling logic independently in five technologies.

## 3. Technologies

| Technology | Implementation |
|---|---|
| Python 3 | Object-oriented scaling engine |
| JavaScript | Node.js scaling engine |
| C++17 | Native compiled scaling engine |
| Java 17 | Object-oriented scaling engine using records |
| PostgreSQL | PL/pgSQL function, table, and reporting view |

## 4. Architecture

The application follows a metric-driven autoscaling architecture.

Application Workload → Metrics Collection → Scaling Decision Engine → Capacity Recommendation → Scaling Controller → Application Instances

The decision engine uses two workload indicators:

- CPU utilization percentage.
- Pending request queue depth.

The scaling controller is responsible for applying the recommended replica count in an actual deployment environment.

The implementations in this project calculate scaling decisions. They do not directly create or terminate cloud infrastructure.

## 5. Scaling Policy

### 5.1 Configuration

| Parameter | Default | Description |
|---|---:|---|
| CPU target | 70% | Desired CPU utilization |
| Scale-out CPU threshold | 75% | CPU threshold for scaling out |
| Scale-in CPU threshold | 30% | CPU threshold for scaling in |
| Queue target | 20 | Target pending requests per instance |
| Scale-in queue threshold | 10 | Maximum queue depth per instance for scale-in |
| Minimum replicas | 2 | Minimum application instances |
| Maximum replicas | 20 | Maximum application instances |
| Maximum scaling step | 3 | Maximum replica change per evaluation |

### 5.2 Required Capacity Calculation

The CPU-based capacity requirement is:

    CPU Required = CEILING(Current Replicas × CPU Utilization / 70)

The queue-based capacity requirement is:

    Queue Required = CEILING(Queue Depth / 20)

The overall required capacity is:

    Required Capacity = MAX(Minimum Replicas, CPU Required, Queue Required)

The final required capacity is restricted by the maximum replica limit.

### 5.3 Scale-Out Conditions

Scale-out is triggered when either condition is satisfied:

    CPU Utilization >= 75%

OR

    Queue Depth > Current Replicas × 20

The desired capacity is:

    Desired = MIN(Required Capacity,
                  Current Replicas + Maximum Scaling Step,
                  Maximum Replicas)

Scale-out does not depend on the scale-in cooldown flag.

### 5.4 Scale-In Conditions

Scale-in requires both conditions:

    CPU Utilization <= 30%

AND

    Queue Depth < Current Replicas × 10

The scale-in cooldown must also have elapsed.

The desired capacity is:

    Desired = MAX(Required Capacity,
                  Current Replicas - Maximum Scaling Step,
                  Minimum Replicas)

### 5.5 Hold Conditions

The engine maintains the current replica count when:

- Workload remains within the hysteresis range.
- Scale-in conditions are satisfied but cooldown is active.
- The minimum replica count has been reached.
- The maximum replica count has been reached and further scale-out is unavailable.
- Calculated demand does not require a replica count change.

## 6. Horizontal Scaling vs Vertical Scaling

| Feature | Horizontal Scaling | Vertical Scaling |
|---|---|---|
| Scaling method | Add or remove instances | Increase or decrease instance resources |
| CPU capacity | Distributed across instances | Increased within an instance |
| Memory capacity | Distributed across instances | Increased within an instance |
| Availability | Supports distributed redundancy | Can retain a single point of failure |
| Implementation | Requires load balancing | Often requires instance resizing |
| Elasticity | Add or remove replicas | Resize existing resources |
| Typical applications | Microservices, web applications, APIs | Databases and resource-intensive workloads |

Horizontal scaling is particularly useful for stateless applications and distributed architectures.

## 7. Implementation Details

### Python

The Python implementation uses:

- Dataclasses for structured scaling results.
- A dedicated AutoScaler class.
- argparse for command-line input.
- Explicit numeric validation.
- Mathematical ceiling operations for capacity calculations.
- Exception handling for invalid input.

### JavaScript

The JavaScript implementation uses:

- Node.js.
- ES6 classes.
- Immutable policy configuration.
- Object.freeze for scaling results.
- Command-line argument parsing.
- Number.isSafeInteger for integer validation.
- CommonJS module exports.

### C++17

The C++ implementation uses:

- Encapsulation through a dedicated class.
- Strongly typed integer and floating-point values.
- std::ceil for capacity calculations.
- std::min and std::max for capacity enforcement.
- std::invalid_argument for validation.
- Exception handling in the main execution function.

### Java 17

The Java implementation uses:

- Object-oriented design.
- Java records for immutable scaling results.
- Encapsulation of scaling configuration.
- HashMap for command-line argument processing.
- Double.isFinite for numeric validation.
- IllegalArgumentException for invalid configurations.

### PostgreSQL

The PostgreSQL implementation includes:

- A dedicated autoscaling schema.
- A persistent scaling history table.
- A PL/pgSQL scaling decision function.
- Database-level CHECK constraints.
- Indexes for decision history.
- A reporting view for scaling statistics.
- Transactional persistence of scaling decisions.

## 8. Execution Instructions

### 8.1 Python

Save the first implementation as:

    autoscaler.py

Execute:

    python autoscaler.py --current 4 --cpu 90 --queue 120 --min 2 --max 20 --step 3

Execute a scale-in scenario:

    python autoscaler.py --current 8 --cpu 15 --queue 10 --min 2 --max 20 --step 3 --cooldown-elapsed

### 8.2 JavaScript

Save the second implementation as:

    autoscaler.js

Execute:

    node autoscaler.js --current 4 --cpu 90 --queue 120 --min 2 --max 20 --step 3

Execute a scale-in scenario:

    node autoscaler.js --current 8 --cpu 15 --queue 10 --min 2 --max 20 --step 3 --cooldown true

### 8.3 C++17

Save the third implementation as:

    autoscaler.cpp

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic autoscaler.cpp -o autoscaler

Execute:

    ./autoscaler --current 4 --cpu 90 --queue 120 --min 2 --max 20 --step 3

On Windows:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic autoscaler.cpp -o autoscaler.exe

    .\autoscaler.exe --current 4 --cpu 90 --queue 120 --min 2 --max 20 --step 3

### 8.4 Java 17

Save the fourth implementation as:

    AutoScaler.java

Compile:

    javac AutoScaler.java

Execute:

    java AutoScaler --current 4 --cpu 90 --queue 120 --min 2 --max 20 --step 3

Execute a scale-in scenario:

    java AutoScaler --current 8 --cpu 15 --queue 10 --min 2 --max 20 --step 3 --cooldown true

### 8.5 PostgreSQL

Save the fifth implementation as:

    autoscaler.sql

Execute using PostgreSQL:

    psql -U postgres -d postgres -f autoscaler.sql

The script creates the autoscaling schema, scaling history table, function, indexes, and reporting view.

To evaluate scaling manually:

    SELECT *
    FROM autoscaling.evaluate_scaling(
        4,
        90,
        120,
        2,
        20,
        3,
        FALSE
    );

To inspect decision history:

    SELECT *
    FROM autoscaling.scaling_history
    ORDER BY evaluated_at DESC;

## 9. Expected Results

The following examples assume the default configuration.

| Current | CPU | Queue | Cooldown | Action | Desired |
|---:|---:|---:|---|---|---:|
| 4 | 90% | 120 | No | SCALE_OUT | 7 |
| 8 | 15% | 10 | Yes | SCALE_IN | 5 |
| 8 | 15% | 10 | No | HOLD | 8 |
| 4 | 55% | 50 | Yes | HOLD | 4 |
| 20 | 95% | 500 | No | HOLD | 20 |
| 2 | 10% | 0 | Yes | HOLD | 2 |

The projected CPU utilization is calculated as:

    Projected CPU = Current CPU × Current Replicas / Desired Replicas

For example:

    Current Replicas = 4
    CPU Utilization = 90%
    Desired Replicas = 7

    Projected CPU = 90 × 4 / 7

    Projected CPU = 51.43%

This is a simplified capacity estimate assuming uniform workload distribution.

## 10. Input Validation and Security

The implementations enforce the following validation rules:

- Minimum replica count must be at least one.
- Maximum replicas cannot be below minimum replicas.
- Current replicas must remain within configured limits.
- CPU utilization must be between 0 and 100.
- Queue depth cannot be negative.
- Maximum scaling step must be positive.
- Cooldown input must be a valid boolean.
- Invalid command-line options are rejected.
- Non-finite CPU values are rejected.
- PostgreSQL constraints protect persisted records.

For production deployment, additional security controls should include:

- Authenticated access to the scaling controller.
- Role-based access control.
- Restricted database permissions.
- Secure metrics collection.
- Audit logging.
- Protected service credentials.
- Input validation at the API boundary.
- Rate limiting of scaling operations.

## 11. Complexity Analysis

Let:

- n = Number of application instances.
- m = Number of workload metrics.
- h = Number of stored scaling history records.

### Scaling Decision Engine

The algorithm evaluates two metrics:

1. CPU utilization.
2. Queue depth.

It performs a fixed number of arithmetic and comparison operations.

Time complexity:

    O(1)

Auxiliary space complexity:

    O(1)

The complexity does not depend on the number of running application instances because the algorithm evaluates aggregate metrics rather than processing every instance individually.

### PostgreSQL

The scaling decision function performs a fixed number of calculations and one history insertion.

Decision computation:

    O(1)

History insertion:

    O(log h) expected index-maintenance cost for the indexed columns, subject to database storage and execution characteristics.

Historical reporting:

    Depends on the number of records and the selected query plan.

## 12. Testing Scenarios

The following cases should be evaluated:

| Test | Input Condition | Expected Behavior |
|---|---|---|
| 1 | CPU above 75% | Scale out |
| 2 | Queue exceeds target capacity | Scale out |
| 3 | CPU below 30%, low queue, cooldown elapsed | Scale in |
| 4 | CPU below 30%, low queue, cooldown active | Hold |
| 5 | Moderate CPU and queue | Hold |
| 6 | Maximum replicas reached | Hold |
| 7 | Minimum replicas reached | Hold |
| 8 | CPU below zero | Reject input |
| 9 | CPU above 100% | Reject input |
| 10 | Negative queue depth | Reject input |
| 11 | Maximum replicas below minimum | Reject configuration |
| 12 | Zero scaling step | Reject configuration |
| 13 | Non-finite CPU value | Reject input |
| 14 | Large queue depth | Respect maximum replica limit |

## 13. Production Deployment Considerations

This project implements a scaling decision engine, not a complete production autoscaling controller.

A production system requires additional components.

### Metrics Collection

Suitable monitoring systems include:

- Prometheus.
- OpenTelemetry.
- Grafana.
- Cloud-native monitoring services.

Metrics should be collected over defined observation windows to reduce the impact of temporary workload spikes.

### Orchestration

The scaling recommendations can be integrated with:

- Kubernetes Horizontal Pod Autoscaler.
- Kubernetes custom metrics adapters.
- Container orchestration platforms.
- Cloud virtual machine autoscaling groups.
- Managed container services.

### Load Balancing

New instances must be registered with the load balancer and marked healthy before receiving production traffic.

Instances scheduled for removal should be drained gracefully.

### Cooldown and Stability

Production systems should use:

- Scale-out and scale-in stabilization windows.
- Minimum instance availability.
- Health checks.
- Graceful shutdown.
- Maximum scaling rates.
- Retry mechanisms.
- Protection against repeated scaling actions.

### Cost Management

Scaling decisions should consider:

- Compute resource costs.
- Network costs.
- Storage costs.
- Minimum availability requirements.
- Peak workload patterns.
- Instance startup time.

### Stateful Applications

Horizontal scaling of stateful services requires additional planning for:

- Data consistency.
- Replication.
- Session management.
- Distributed locking.
- Persistent storage.
- Database connection limits.

## 14. Limitations

This implementation uses a simplified scaling model.

It assumes:

- CPU utilization represents aggregate application workload.
- Queue depth is a meaningful indicator of pending demand.
- Workload is distributed uniformly across replicas.
- Each replica has comparable processing capacity.
- Scaling operations are performed by an external controller.
- The supplied cooldown status is accurate.

The engine does not independently collect metrics, provision infrastructure, monitor instance health, or guarantee workload distribution.

Real deployments should use historical metrics, latency measurements, error rates, availability targets, and application-specific capacity testing.

## 15. Future Enhancements

Potential extensions include:

1. Predictive autoscaling using machine learning.
2. Time-series workload forecasting.
3. Request-per-second-based scaling.
4. Response-latency-based scaling.
5. Kubernetes HPA integration.
6. Cloud autoscaling API integration.
7. Cost-aware scaling optimization.
8. Multi-region elasticity.
9. Anomaly detection for sudden workload changes.
10. Reinforcement-learning-based capacity optimization.
11. Automated scale-out and scale-in execution.
12. Real-time monitoring dashboards.

## 16. Learning Outcomes

After completing this project, developers should understand:

- Horizontal scaling.
- Elasticity in cloud computing.
- Reactive autoscaling policies.
- CPU-based capacity estimation.
- Queue-based workload estimation.
- Scaling thresholds.
- Hysteresis and cooldown mechanisms.
- Replica management.
- Resource optimization.
- PostgreSQL-based operational auditing.
- Cross-language implementation of a common algorithm.

## 17. Conclusion

This project demonstrates a common horizontal autoscaling policy through independent Python, JavaScript, C++17, Java 17, and PostgreSQL implementations.

The system evaluates workload indicators, estimates required capacity, enforces scaling boundaries, and produces actionable scaling recommendations.

It provides a foundation for understanding elasticity and implementing automated capacity management in distributed cloud applications.
