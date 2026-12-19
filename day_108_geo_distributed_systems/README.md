# Day 108: Geo-Distributed Systems

**Level:** Advanced  
**Module:** Scalability  
**Roadmap focus:** Global traffic routing, regional data placement, residency constraints, replication lag, regional failover and latency-aware placement.

## 1. Problem statement

A global application must route users to a healthy region without violating data-residency rules. The closest region is not always eligible, and a regional outage must not silently send restricted data elsewhere.

The objective is to convert an architecture concept into a small executable model. The code uses deterministic sample data and standard language features so that the core algorithm can be understood without requiring a distributed cluster or paid cloud account.

## 2. Learning objectives

1. Distinguish latency-based routing from residency-aware placement.
2. Explain active-active and active-passive regional patterns, replication lag and failover health checks.
3. Implement an eligible-region selection algorithm and reason about its complexity.
4. Identify consistency, data sovereignty, egress-cost and recovery trade-offs.

## 3. Reference architecture

- Global DNS or anycast entry point
- Global load balancer and health probes
- Regional API gateways and application clusters
- Regional data stores with explicit replication topology
- Policy-aware routing and residency metadata
- Telemetry for latency, errors, saturation and replication lag

A production architecture separates the data plane (serving requests and moving data) from the control plane (configuration, policy, topology and deployment). Failure of either plane should be considered explicitly. Health signals need timestamps and freshness limits; a stale health check is not proof that a region, broker or model is currently safe to use.

## 4. Request or event flow

`POST /route { user_region, residency_domain, operation } → { selected_region, reason, failover }`

Treat each stage as an observable boundary. Record a correlation identifier, decision reason, duration and outcome. Do not log credentials, customer payloads or other sensitive data merely to simplify debugging.

## 5. Key design decisions and trade-offs

1. Latency affinity improves user experience but cannot override residency policy.

2. Active-active can improve availability but introduces conflict resolution and write ownership complexity.

3. Asynchronous replication reduces write latency but creates a measurable recovery point objective.

4. Cross-region failover may increase cost and must be tested rather than assumed.

## 6. Data model and sample exercise

The examples use a compact in-memory model. The SQL file creates a relational representation so that the same design can be queried, constrained and reviewed.

**Sample records**

- `ap-south | IN | true | 42 | 12`
- `ap-southeast | SG | true | 68 | 3`
- `eu-west | EU | true | 95 | 2`
- `us-east | US | false | 28 | 0`

Interpret the sample values before changing the code. Some fields represent hard constraints; others are performance objectives. Mixing those categories can lead to unsafe architecture decisions.

## 7. Implementations

| File | Implementation |
|---|---|
| `day_108_geo_distributed_systems.py` | Python 3 implementation with validation and a readable algorithm. |
| `day_108_geo_distributed_systems.js` | Node.js implementation using built-in language facilities. |
| `day_108_geo_distributed_systems.cpp` | C++17 implementation using standard containers and explicit error handling. |
| `day_108_geo_distributed_systems.java` | Java 17 implementation with typed data structures and reusable methods. |
| `day_108_geo_distributed_systems.sql` | PostgreSQL schema, sample data, constraints and architecture-oriented queries. |
| `README.md` | Architecture explanation, execution guide, complexity and review questions. |

All four programs model the same core concept, but they are independent implementations. They do not open production network ports or modify infrastructure.

## 8. Execution instructions

Run commands from this directory:

```bash
python day_108_geo_distributed_systems.py
node day_108_geo_distributed_systems.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_108_geo_distributed_systems.cpp -o day_demo
./day_demo
javac day_108_geo_distributed_systems.java
java day_108_geo_distributed_systems
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler such as GCC/Clang, Java 17+, and PostgreSQL 14+ for the database exercise.

Execute SQL in a disposable learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_108_geo_distributed_systems.sql
```

The SQL is PostgreSQL-oriented. Review the script before running it in any shared database.

## 9. Complexity analysis

O(R) to inspect R configured regions; O(R log R) if all eligible regions are sorted by latency. A production router can maintain indexed eligible pools and cached health state.

Complexity describes the educational algorithm, not the end-to-end production service. Network round trips, storage I/O, serialization, retries, contention and cache misses can dominate CPU complexity.

## 10. Hands-on extensions

1. Add at least three new records that exercise normal, boundary and failure conditions.
2. Add explicit validation for malformed input and document whether the system should reject, retry or quarantine it.
3. Write a unit test for the most important invariant in this day's design.
4. Add a failure-injection case, such as a node loss, stale replica, duplicate event, late message, model timeout or unavailable dependency.
5. Add an architecture diagram to your notes and label the trust boundaries, data stores, network calls and recovery path.
6. Compare the program output with the PostgreSQL query results and explain any difference.

## 11. Production-readiness checklist

- Define functional requirements, capacity assumptions, service boundaries and non-functional objectives before selecting tools.
- Identify the failure model: process crash, host loss, network partition, overload, stale data, operator error and dependency outage.
- Apply authentication, authorization, least privilege, encryption and secrets management at every trust boundary.
- Add timeouts, bounded retries with jitter, backpressure, idempotency and explicit overload behavior.
- Measure user-visible latency, error rate, saturation and recovery behavior; define SLI/SLO targets.
- Automate repeatable deployment and rollback, but require approval for destructive or irreversible changes.
- Test backup/restore and disaster recovery; verify the recovery process with measured evidence.
- Preserve audit events and decision reasons without collecting unnecessary sensitive payloads.

## 12. Completion criteria

- [ ] Explain the problem and reference architecture in your own words.
- [ ] Run the Python, JavaScript, C++17 and Java examples.
- [ ] Run the PostgreSQL script and understand its constraints and queries.
- [ ] Complete the six hands-on extensions or document why a particular extension is not applicable.
- [ ] State at least two design trade-offs and one failure mode that the demo does not fully model.

## 13. Review questions

1. Which requirement is a hard constraint, and which is an optimization objective?
2. What is the most important invariant the implementation must preserve?
3. What happens when a dependency is slow, unavailable or returns stale information?
4. How would the architecture change at 10 times and 100 times the current load?
5. Which evidence would you retain to investigate a production incident?

**Important:** The project is an educational reference implementation. Sample data is synthetic. Do not commit passwords, API keys, private certificates, personal data or production connection strings.
