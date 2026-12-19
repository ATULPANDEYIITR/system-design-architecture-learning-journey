# Day 112: Stream Processing

**Level:** Expert  
**Module:** Distributed Systems  
**Roadmap focus:** Event-time processing, windows, watermarks, late events, stateful aggregation and stream delivery guarantees.

## 1. Problem statement

Continuously arriving events must be aggregated even though they may arrive out of order. A robust processor distinguishes event time from processing time and defines what happens to late records.

The goal is to make the key architectural invariant executable in a small, deterministic example. Sample records are synthetic; the programs do not connect to a live broker, data warehouse, model endpoint or vector database.

## 2. Learning objectives

1. Differentiate event time and processing time.
2. Implement a tumbling-window aggregate with an allowed-lateness policy.
3. Explain watermarks, late events, state retention and replay.
4. Compare event-at-a-time and micro-batch processing.

## 3. Reference architecture

- Event producers
- Partitioned durable log
- Stream processor with keyed state
- Event-time window and watermark
- Late-event side output
- Checkpointed sink or materialized view

Separate the data plane (events, records, model requests and payloads) from the control plane (schemas, scheduling, model routing and policy). Every boundary should define authentication, timeouts, error handling and ownership.

## 4. End-to-end flow

`consume(event) → validate event timestamp → assign event-time window → update keyed state → advance watermark → emit result or late-event side output`

The example focuses on the central algorithm. A production service also requires service discovery, durable state, concurrency control, secrets management, metrics, tracing, alerting and a tested recovery procedure.

## 5. Design trade-offs

1. Smaller windows reduce freshness delay but increase overhead.

2. A watermark estimates completeness; it cannot prove that no older event will arrive.

3. Late events can be dropped, routed to a side output or used to revise prior aggregates.

4. Exactly-once state updates require checkpoint and sink cooperation, not merely an event processor.

## 6. Sample data

evt-1|payments|120|10:00:05Z; evt-2|payments|80|10:00:20Z; evt-3|payments|60|10:01:10Z; evt-4|orders|200|10:00:40Z; evt-5|payments|30|09:59:40Z

Use the sample to test the normal case, boundary conditions and failures. Before changing a value, predict the expected behavior and then compare the result.

## 7. File guide

| File | Purpose |
|---|---|
| `day_112_stream_processing.py` | Python reference implementation with reusable methods and validation. |
| `day_112_stream_processing.js` | Node.js implementation using native collections and functions. |
| `day_112_stream_processing.cpp` | C++17 implementation with typed structures and standard containers. |
| `day_112_stream_processing.java` | Java 17 implementation using records/classes and typed collections. |
| `day_112_stream_processing.sql` | PostgreSQL schema, constraints, sample data and query examples. |
| `README.md` | Architecture, design choices, execution guide, testing and review questions. |

The four programs implement the same teaching scenario in different languages. They are not drop-in production components.

## 8. Run instructions

```bash
python day_112_stream_processing.py
node day_112_stream_processing.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_stream_processing.cpp -o day_demo
./day_demo
javac day_112_stream_processing.java
java day_112_stream_processing
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL exercise in a disposable database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_112_stream_processing.sql
```

## 9. Complexity and scale

O(E) to process E events with hash-based keyed state. A naive store may retain O(K×W) state for K active keys and W windows. Production systems need TTL, partition ownership and checkpointing.

Network round trips, storage I/O, serialization, retries, contention and cache misses may dominate CPU complexity. Measure the whole request path rather than optimizing only the in-memory algorithm.

## 10. Hands-on extension tasks

1. Add tests for empty, malformed, duplicated and boundary input.
2. Add one failure-injection scenario and specify retry, timeout, fallback and alert behavior.
3. Add identifiers and timestamps for tracing a request or record through all components.
4. Compare in-memory behavior with the relational schema and identify differences in durability and concurrency.
5. Propose a partitioning strategy for a tenfold increase in throughput and a hundredfold increase in stored data.
6. Document a production gap that the small example deliberately does not solve.

## 11. Production readiness

- Version schemas, data contracts, model metadata and task definitions.
- Enforce authentication, authorization, privacy, tenant isolation and least privilege.
- Apply bounded queues, rate limits, timeouts, retry budgets and backpressure.
- Make retries safe with idempotency keys or transactional writes.
- Measure latency percentiles, errors, saturation, data freshness and recovery behavior.
- Test replay, backfill, failover, restore and rollback procedures.
- Preserve audit evidence and decision reasons while avoiding unnecessary sensitive data.
- Separate detection from remediation; irreversible operations need controlled approval.

## 12. Completion checklist

- [ ] Explain the problem and architecture in your own words.
- [ ] Run all four language implementations.
- [ ] Execute the PostgreSQL script and inspect the query output.
- [ ] Add at least one edge-case test and one failure-injection test.
- [ ] Explain two design trade-offs and one limitation of the reference implementation.

## 13. Review questions

1. What invariant must always hold for this design to be correct?
2. Which failure mode can cause silent data loss or incorrect results?
3. How are retries, duplicate work and partial completion handled?
4. What becomes the bottleneck when the system scales horizontally?
5. What evidence is required to diagnose, audit and recover from failure?

**Security note:** Use synthetic data only. Do not commit API keys, database passwords, private documents, customer data or production connection strings.
