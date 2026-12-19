# Day 116: LLM Application Architecture

**Level:** Expert  
**Module:** Modern Architecture  
**Roadmap focus:** Prompt orchestration, model gateway, caching, token budgets, retries, fallback, guardrails, evaluation and observability.

## 1. Problem statement

A production LLM application is more than a model call. It needs request validation, prompt assembly, tenant-aware policy, token and cost budgets, model routing, retries, fallback, output validation and traceable evaluation.

This repository exercise provides an executable architecture model using synthetic data. It is intentionally smaller than a production implementation, but the main algorithm, key invariants and important failure boundaries are represented in code.

## 2. Learning objectives

1. Separate application orchestration from the model provider.
2. Implement token-budget validation, deterministic caching and bounded fallback.
3. Explain prompt/version management, tool permissions and output validation.
4. Identify latency, cost, quality and privacy trade-offs in an LLM workflow.

## 3. Reference architecture

- Client and authenticated API gateway
- Input validation, prompt-injection controls and privacy filters
- Prompt templates and retrieval/tool orchestration
- Model gateway, cache and provider adapters
- Primary model, fallback model and retry budget
- Output validation, usage metering and traces

Separate control-plane responsibilities (configuration, metadata, routing, policy and deployment) from data-plane responsibilities (request processing, message delivery, media playback and storage). Each boundary needs an explicit owner, contract, timeout and failure behavior.

## 4. End-to-end API and flow

`authenticate → validate prompt and policy → enforce token budget → tenant-aware cache → model gateway → bounded retry/fallback → output checks → usage/audit log`

For a real design, specify request/response schemas, authentication, authorization, idempotency, pagination, error semantics and backward-compatible versioning. Instrument each hop with a correlation ID.

## 5. Architecture trade-offs

1. A semantic cache improves cost and latency but requires tenant-aware keys and freshness rules.

2. Retries can recover transient errors but amplify load; use bounded attempts, exponential backoff and jitter.

3. Fallback models improve availability but may have different quality and safety characteristics.

4. Prompt templates and tool schemas must be versioned, tested and audited like application code.

## 6. Capacity and sample-data notes

Request A: 900 input tokens; primary model timeout; fallback succeeds. Request B: same normalized prompt and tenant key; served from cache. Request C: 9,000 input tokens; exceeds configured budget and is rejected.

Use explicit assumptions. Separate hard requirements (security, access policy, data integrity and legal constraints) from optimization goals (cost, latency, throughput and storage efficiency). A design should state what it does when a hard constraint cannot be met.

## 7. Files and implementation details

| File | Purpose |
|---|---|
| `day_116_llm_application_architecture.py` | Python 3 model with named functions and validation. |
| `day_116_llm_application_architecture.js` | Node.js implementation using native APIs and collections. |
| `day_116_llm_application_architecture.cpp` | C++17 model using typed structs and standard library containers. |
| `day_116_llm_application_architecture.java` | Java 17 implementation using records, classes and collections. |
| `day_116_llm_application_architecture.sql` | PostgreSQL schema, uniqueness/check constraints, sample data and queries. |
| `README.md` | This architecture guide, run instructions, tests and design-review prompts. |

The four source implementations are independent, deterministic demonstrations. They do not deploy cloud infrastructure, open network ports, contact a model provider or expose a public service.

## 8. Execution

```bash
python day_116_llm_application_architecture.py
node day_116_llm_application_architecture.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_116_llm_application_architecture.cpp -o day_demo
./day_demo
javac day_116_llm_application_architecture.java
java day_116_llm_application_architecture
```

Requirements: Python 3.10+, Node.js 18+, C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL script in an isolated learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_116_llm_application_architecture.sql
```

## 9. Complexity and scaling

O(1) average cache lookup and O(A) provider attempts for A bounded attempts. Tokenization cost grows with input length. Latency is the sum of orchestration, retrieval, queueing, inference and validation stages.

For production sizing, include network calls, serialization, cache hit rates, storage I/O, contention, replication, failover headroom and cost. Validate estimates using load tests and real usage distributions rather than a single average.

## 10. Hands-on extensions

1. Write down at least five functional requirements and five measurable non-functional requirements.
2. Add a boundary test and a negative test for the core algorithm.
3. Add a simulated dependency outage and specify timeout, retry, fallback and operator alert behavior.
4. Identify hot keys, large tenants or high-volume objects and propose an isolation strategy.
5. Add observability fields: trace ID, tenant or object ID, operation, outcome, duration and policy version.
6. Compare the sample database model with the in-memory implementation and identify differences in durability and concurrency.
7. Draw a high-level architecture showing trust boundaries, data stores, caches, async queues and recovery paths.

## 11. Production design checklist

- Define the workload, growth curve, geographic constraints, availability objective and data-retention rules.
- Establish service boundaries, API contracts, versioning and ownership.
- Apply least privilege, authentication, authorization, encryption and secrets management.
- Add timeouts, bounded retries, rate limiting, backpressure and idempotency.
- Partition data using a documented key and have a plan for hot partitions and resharding.
- Use caching deliberately and document invalidation and stale-read behavior.
- Define SLI/SLO targets, error budgets, alert ownership, on-call and incident runbooks.
- Test recovery, restore, rollback and regional failover with measured results.
- Track unit economics: infrastructure cost per request, tenant, video minute or model response as relevant.

## 12. Completion checklist

- [ ] Explain the architecture and its key service boundaries.
- [ ] Run all four programming-language examples.
- [ ] Execute the PostgreSQL exercise and review its indexes and constraints.
- [ ] Add at least two new tests and one failure scenario.
- [ ] Defend two architecture trade-offs with workload assumptions.
- [ ] Record one production limitation and a concrete path to address it.

## 13. System-design interview questions

1. What are the peak and steady-state traffic assumptions? How were they estimated?
2. Which components are stateful, and how do they scale and recover?
3. What are the consistency and ordering guarantees?
4. How does the system handle a hot key, unavailable region or slow dependency?
5. Which SLOs determine whether the design is successful?
6. What is the cost and operational complexity of the proposed trade-off?

**Security note:** These examples use synthetic values. Do not commit API credentials, signing keys, personal information, private media or production connection strings.
