# Day 113: Data Pipelines

**Level:** Expert  
**Module:** Distributed Systems  
**Roadmap focus:** Batch versus streaming data movement, ETL/ELT, DAG orchestration, dependencies, idempotent sinks and data quality.

## 1. Problem statement

A data platform must ingest, validate, transform and publish datasets reliably. A downstream aggregate must not run before upstream data is complete and validated.

The goal is to make the key architectural invariant executable in a small, deterministic example. Sample records are synthetic; the programs do not connect to a live broker, data warehouse, model endpoint or vector database.

## 2. Learning objectives

1. Compare batch, micro-batch and streaming architectures.
2. Model a pipeline as a directed acyclic graph.
3. Implement dependency-aware topological scheduling and cycle detection.
4. Explain idempotent writes, data contracts, lineage, retries and backfills.

## 3. Reference architecture

- Source systems and change-data capture
- Landing/raw zone
- Schema and quality validation
- Transformation and enrichment tasks
- Curated warehouse or lakehouse tables
- Orchestrator, lineage, monitoring and retry controls

Separate the data plane (events, records, model requests and payloads) from the control plane (schemas, scheduling, model routing and policy). Every boundary should define authentication, timeouts, error handling and ownership.

## 4. End-to-end flow

`schedule(run_id) → validate input contracts → execute ready DAG tasks → persist checkpoints → publish curated dataset`

The example focuses on the central algorithm. A production service also requires service discovery, durable state, concurrency control, secrets management, metrics, tracing, alerting and a tested recovery procedure.

## 5. Design trade-offs

1. Batch suits large bounded datasets and historical backfills; streaming reduces freshness delay but adds operational complexity.

2. DAG dependencies express ordering but do not guarantee data quality.

3. Idempotent tasks make retries safe; use partition overwrite or merge on business keys rather than blind appends.

4. Backfills need isolation and rate controls so they do not starve fresh workloads.

## 6. Sample data

extract_orders → validate_orders → deduplicate_orders → build_daily_sales → publish_metrics; extract_customers may run in parallel before join_customers.

Use the sample to test the normal case, boundary conditions and failures. Before changing a value, predict the expected behavior and then compare the result.

## 7. File guide

| File | Purpose |
|---|---|
| `day_113_data_pipelines.py` | Python reference implementation with reusable methods and validation. |
| `day_113_data_pipelines.js` | Node.js implementation using native collections and functions. |
| `day_113_data_pipelines.cpp` | C++17 implementation with typed structures and standard containers. |
| `day_113_data_pipelines.java` | Java 17 implementation using records/classes and typed collections. |
| `day_113_data_pipelines.sql` | PostgreSQL schema, constraints, sample data and query examples. |
| `README.md` | Architecture, design choices, execution guide, testing and review questions. |

The four programs implement the same teaching scenario in different languages. They are not drop-in production components.

## 8. Run instructions

```bash
python day_113_data_pipelines.py
node day_113_data_pipelines.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_data_pipelines.cpp -o day_demo
./day_demo
javac day_113_data_pipelines.java
java day_113_data_pipelines
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL exercise in a disposable database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_113_data_pipelines.sql
```

## 9. Complexity and scale

Kahn's topological sort is O(V+E) for V tasks and E dependencies. Pipeline duration is bounded by the critical path when independent tasks execute concurrently.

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
