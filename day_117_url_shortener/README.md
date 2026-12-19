# Day 117: Design a URL Shortener

**Level:** Expert  
**Module:** System Design Practice  
**Roadmap focus:** Requirements, APIs, Base62 key generation, redirect lookup, database schema, cache, analytics, expiry and abuse prevention.

## 1. Problem statement

Design a service that accepts a long URL, returns a compact key and redirects requests to the original destination at high read volume. The design must address collisions, key uniqueness, expiry, abuse and analytics.

This repository exercise provides an executable architecture model using synthetic data. It is intentionally smaller than a production implementation, but the main algorithm, key invariants and important failure boundaries are represented in code.

## 2. Learning objectives

1. Define create and redirect APIs and functional/non-functional requirements.
2. Implement reversible Base62 encoding for numeric identifiers.
3. Explain database uniqueness, cache-aside reads, hot keys and TTL.
4. Calculate read/write ratio and distinguish redirect latency from analytics processing.

## 3. Reference architecture

- API gateway and rate limiter
- Short-key generator (sequence or collision-resistant ID)
- Mapping database with unique short key
- Hot-key cache
- Redirect service and HTTP 301/302 policy
- Asynchronous click analytics and abuse scanner

Separate control-plane responsibilities (configuration, metadata, routing, policy and deployment) from data-plane responsibilities (request processing, message delivery, media playback and storage). Each boundary needs an explicit owner, contract, timeout and failure behavior.

## 4. End-to-end API and flow

`POST /v1/urls → validate scheme and destination → allocate unique ID → Base62 encode → persist mapping; GET /{code} → cache lookup → DB lookup → redirect → async click event`

For a real design, specify request/response schemas, authentication, authorization, idempotency, pagination, error semantics and backward-compatible versioning. Instrument each hop with a correlation ID.

## 5. Architecture trade-offs

1. A sequence plus Base62 is compact and collision-free within one allocator but can reveal creation order.

2. Random keys reduce predictability but require collision checks and enough entropy.

3. 301 redirects may be cached aggressively; 302 gives more control over analytics and destination changes.

4. Analytics should be asynchronous so click tracking does not dominate redirect latency.

## 6. Capacity and sample-data notes

id 125 → Base62 key 'cb'; short URL /cb → destination; mapping can expire at a configured timestamp.

Use explicit assumptions. Separate hard requirements (security, access policy, data integrity and legal constraints) from optimization goals (cost, latency, throughput and storage efficiency). A design should state what it does when a hard constraint cannot be met.

## 7. Files and implementation details

| File | Purpose |
|---|---|
| `day_117_url_shortener.py` | Python 3 model with named functions and validation. |
| `day_117_url_shortener.js` | Node.js implementation using native APIs and collections. |
| `day_117_url_shortener.cpp` | C++17 model using typed structs and standard library containers. |
| `day_117_url_shortener.java` | Java 17 implementation using records, classes and collections. |
| `day_117_url_shortener.sql` | PostgreSQL schema, uniqueness/check constraints, sample data and queries. |
| `README.md` | This architecture guide, run instructions, tests and design-review prompts. |

The four source implementations are independent, deterministic demonstrations. They do not deploy cloud infrastructure, open network ports, contact a model provider or expose a public service.

## 8. Execution

```bash
python day_117_url_shortener.py
node day_117_url_shortener.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_url_shortener.cpp -o day_demo
./day_demo
javac day_117_url_shortener.java
java day_117_url_shortener
```

Requirements: Python 3.10+, Node.js 18+, C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL script in an isolated learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_117_url_shortener.sql
```

## 9. Complexity and scaling

Base62 encode/decode is O(log_62 N) in key length. Mapping lookup is O(1) average with a hash index or O(log N) with a B-tree. Redirect traffic is commonly much higher than creation traffic.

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
