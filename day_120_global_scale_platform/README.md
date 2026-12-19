# Day 120: Design a Global-Scale Platform

**Level:** Expert Mastery  
**Module:** System Design Mastery  
**Roadmap focus:** Requirements → estimation → architecture → scaling → reliability → security → trade-offs for a geographically distributed platform.

## 1. Problem statement

Design a globally available platform for a large user base. Estimate peak request and storage load, partition by tenant, route users to healthy regions, and define reliability and security boundaries.

This repository exercise provides an executable architecture model using synthetic data. It is intentionally smaller than a production implementation, but the main algorithm, key invariants and important failure boundaries are represented in code.

## 2. Learning objectives

1. Translate product assumptions into QPS, bandwidth and storage estimates.
2. Design region placement, tenant partitioning and failure isolation.
3. Explain shard-key selection, hot partitions, replication and consistency.
4. Define SLOs, RTO/RPO, abuse controls, observability and cost guardrails.

## 3. Reference architecture

- Global DNS/anycast and edge caching
- Regional API gateways and stateless services
- Tenant-aware routing and shard directory
- Partitioned regional data stores and replication
- Event backbone and asynchronous workflows
- Global telemetry, SLOs and disaster recovery control plane

Separate control-plane responsibilities (configuration, metadata, routing, policy and deployment) from data-plane responsibilities (request processing, message delivery, media playback and storage). Each boundary needs an explicit owner, contract, timeout and failure behavior.

## 4. End-to-end API and flow

`estimate traffic and storage → shard by tenant key → route to healthy region under residency rules → serve and cache → replicate data/events → monitor SLO and cost`

For a real design, specify request/response schemas, authentication, authorization, idempotency, pagination, error semantics and backward-compatible versioning. Instrument each hop with a correlation ID.

## 5. Architecture trade-offs

1. Global active-active improves regional availability but complicates writes, conflict resolution and data residency.

2. A tenant key provides locality but a few large tenants can create hot shards; plan resharding and isolation.

3. Caching reduces read load but adds invalidation and stale-data behavior.

4. Capacity headroom protects against peaks and failover but increases cost; use measured demand and load tests.

## 6. Capacity and sample-data notes

DAU 10,000,000; 30 requests/user/day; peak factor 4; event 1.5 KB; 30-day retention; replication factor 3; 64 logical shards.

Use explicit assumptions. Separate hard requirements (security, access policy, data integrity and legal constraints) from optimization goals (cost, latency, throughput and storage efficiency). A design should state what it does when a hard constraint cannot be met.

## 7. Files and implementation details

| File | Purpose |
|---|---|
| `day_120_global_scale_platform.py` | Python 3 model with named functions and validation. |
| `day_120_global_scale_platform.js` | Node.js implementation using native APIs and collections. |
| `day_120_global_scale_platform.cpp` | C++17 model using typed structs and standard library containers. |
| `day_120_global_scale_platform.java` | Java 17 implementation using records, classes and collections. |
| `day_120_global_scale_platform.sql` | PostgreSQL schema, uniqueness/check constraints, sample data and queries. |
| `README.md` | This architecture guide, run instructions, tests and design-review prompts. |

The four source implementations are independent, deterministic demonstrations. They do not deploy cloud infrastructure, open network ports, contact a model provider or expose a public service.

## 8. Execution

```bash
python day_120_global_scale_platform.py
node day_120_global_scale_platform.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_global_scale_platform.cpp -o day_demo
./day_demo
javac day_120_global_scale_platform.java
java day_120_global_scale_platform
```

Requirements: Python 3.10+, Node.js 18+, C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL script in an isolated learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_120_global_scale_platform.sql
```

## 9. Complexity and scaling

The estimator runs in O(1). Shard lookup is O(1) average with a hash directory. In a real system, global routing, replication, consistency, cache invalidation and hot-tenant management dominate.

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
