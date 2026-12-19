# Day 114: AI System Architecture

**Level:** Expert  
**Module:** Modern Architecture  
**Roadmap focus:** Model serving, inference pipelines, model routing, batching, observability, safety, privacy and cost control.

## 1. Problem statement

An AI product must select a model meeting context, latency and availability constraints while controlling cost and providing a safe fallback.

The goal is to make the key architectural invariant executable in a small, deterministic example. Sample records are synthetic; the programs do not connect to a live broker, data warehouse, model endpoint or vector database.

## 2. Learning objectives

1. Trace the online inference request from gateway to response.
2. Select a model using capability, context, health, latency and cost constraints.
3. Explain batching, autoscaling, GPU memory and model versioning.
4. Design safety, privacy, evaluation and observability around inference.

## 3. Reference architecture

- Authenticated inference API
- Request validation, safety and privacy controls
- Feature and prompt preparation
- Model router and model registry
- Inference servers, GPU pools and dynamic batching
- Postprocessing, evaluation and telemetry

Separate the data plane (events, records, model requests and payloads) from the control plane (schemas, scheduling, model routing and policy). Every boundary should define authentication, timeouts, error handling and ownership.

## 4. End-to-end flow

`POST /v1/infer {task, input_tokens, latency_budget_ms} → policy check → model selection → inference → response validation`

The example focuses on the central algorithm. A production service also requires service discovery, durable state, concurrency control, secrets management, metrics, tracing, alerting and a tested recovery procedure.

## 5. Design trade-offs

1. Larger models may improve capability but increase cost, latency and capacity pressure.

2. Dynamic batching improves accelerator utilization but can increase queueing delay.

3. Routing must consider task capability, safety and version, not price alone.

4. Fallbacks should preserve task semantics and reveal degraded quality where appropriate.

## 6. Sample data

small-fast|classification|4096 context|180 ms p95|$0.20/1K tokens; balanced|general|16000|450 ms|$0.80; large-reasoning|reasoning|64000|1100 ms|$3.50; offline-model|general|32000|300 ms|unhealthy

Use the sample to test the normal case, boundary conditions and failures. Before changing a value, predict the expected behavior and then compare the result.

## 7. File guide

| File | Purpose |
|---|---|
| `day_114_ai_system_architecture.py` | Python reference implementation with reusable methods and validation. |
| `day_114_ai_system_architecture.js` | Node.js implementation using native collections and functions. |
| `day_114_ai_system_architecture.cpp` | C++17 implementation with typed structures and standard containers. |
| `day_114_ai_system_architecture.java` | Java 17 implementation using records/classes and typed collections. |
| `day_114_ai_system_architecture.sql` | PostgreSQL schema, constraints, sample data and query examples. |
| `README.md` | Architecture, design choices, execution guide, testing and review questions. |

The four programs implement the same teaching scenario in different languages. They are not drop-in production components.

## 8. Run instructions

```bash
python day_114_ai_system_architecture.py
node day_114_ai_system_architecture.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_ai_system_architecture.cpp -o day_demo
./day_demo
javac day_114_ai_system_architecture.java
java day_114_ai_system_architecture
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL exercise in a disposable database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_114_ai_system_architecture.sql
```

## 9. Complexity and scale

O(M) for M registered models in the simple selector. Production routing uses capability indexes and refreshed telemetry; capacity depends on token throughput, batch size, accelerator memory and sequence length.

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
