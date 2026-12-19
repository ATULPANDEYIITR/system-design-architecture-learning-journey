# Day 111: Exactly-Once vs At-Least-Once

**Level:** Expert  
**Module:** Distributed Systems  
**Roadmap focus:** Delivery semantics, acknowledgements, retries, duplicate processing, idempotency keys and transactional deduplication.

## 1. Problem statement

A consumer may process an event and crash before acknowledging it. The broker redelivers the event, so the business effect can be applied twice unless the consumer is idempotent.

The objective is to convert an architecture concept into a small executable model. The code uses deterministic sample data and standard language features so that the core algorithm can be understood without requiring a distributed cluster or paid cloud account.

## 2. Learning objectives

1. Explain at-most-once, at-least-once and effectively-once processing.
2. Demonstrate how a lost acknowledgement causes redelivery.
3. Implement an idempotent consumer using a stable event identifier.
4. Explain why exactly-once claims require defining the boundary, transaction and external side effects.

## 3. Reference architecture

- Durable event broker
- Consumer group and offset/acknowledgement
- Idempotency key / inbox table
- Business state update
- Transactional outbox for downstream events
- Retry and dead-letter queue

A production architecture separates the data plane (serving requests and moving data) from the control plane (configuration, policy, topology and deployment). Failure of either plane should be considered explicitly. Health signals need timestamps and freshness limits; a stale health check is not proof that a region, broker or model is currently safe to use.

## 4. Request or event flow

`consume(event_id, payload) → BEGIN → INSERT processed_event ON CONFLICT DO NOTHING → apply effect only if new → COMMIT → acknowledge`

Treat each stage as an observable boundary. Record a correlation identifier, decision reason, duration and outcome. Do not log credentials, customer payloads or other sensitive data merely to simplify debugging.

## 5. Key design decisions and trade-offs

1. At-least-once delivery favors avoiding data loss but permits duplicates.

2. At-most-once avoids duplicates by not retrying but can lose events.

3. Exactly-once is usually scoped to a transactional boundary; external payment or email providers need their own idempotency support.

4. Deduplication records must be retained at least as long as the replay/retry horizon.

## 6. Data model and sample exercise

The examples use a compact in-memory model. The SQL file creates a relational representation so that the same design can be queried, constrained and reviewed.

**Sample records**

- `evt-1001 | order-paid | 500`
- `evt-1002 | order-paid | 750`
- `evt-1001 | order-paid | 500`
- `evt-1003 | refund-issued | 250`
- `evt-1002 | order-paid | 750`

Interpret the sample values before changing the code. Some fields represent hard constraints; others are performance objectives. Mixing those categories can lead to unsafe architecture decisions.

## 7. Implementations

| File | Implementation |
|---|---|
| `day_111_exactly_once_vs_at_least_once.py` | Python 3 implementation with validation and a readable algorithm. |
| `day_111_exactly_once_vs_at_least_once.js` | Node.js implementation using built-in language facilities. |
| `day_111_exactly_once_vs_at_least_once.cpp` | C++17 implementation using standard containers and explicit error handling. |
| `day_111_exactly_once_vs_at_least_once.java` | Java 17 implementation with typed data structures and reusable methods. |
| `day_111_exactly_once_vs_at_least_once.sql` | PostgreSQL schema, sample data, constraints and architecture-oriented queries. |
| `README.md` | Architecture explanation, execution guide, complexity and review questions. |

All four programs model the same core concept, but they are independent implementations. They do not open production network ports or modify infrastructure.

## 8. Execution instructions

Run commands from this directory:

```bash
python day_111_exactly_once_vs_at_least_once.py
node day_111_exactly_once_vs_at_least_once.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_exactly_once_vs_at_least_once.cpp -o day_demo
./day_demo
javac day_111_exactly_once_vs_at_least_once.java
java day_111_exactly_once_vs_at_least_once
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler such as GCC/Clang, Java 17+, and PostgreSQL 14+ for the database exercise.

Execute SQL in a disposable learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_111_exactly_once_vs_at_least_once.sql
```

The SQL is PostgreSQL-oriented. Review the script before running it in any shared database.

## 9. Complexity analysis

O(1) average lookup per event with a hash set or unique index. Storage grows with retained idempotency keys; TTL/partitioning must reflect the replay horizon.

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
