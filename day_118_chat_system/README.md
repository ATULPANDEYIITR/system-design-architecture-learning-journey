# Day 118: Design a Chat System

**Level:** Expert  
**Module:** System Design Practice  
**Roadmap focus:** WebSockets, message persistence, conversation ordering, presence, delivery/read receipts, fan-out and offline delivery.

## 1. Problem statement

Design a chat backend supporting one-to-one and group conversations. Messages need durable storage, per-conversation ordering, retries without duplicates, online delivery and replay for offline users.

This repository exercise provides an executable architecture model using synthetic data. It is intentionally smaller than a production implementation, but the main algorithm, key invariants and important failure boundaries are represented in code.

## 2. Learning objectives

1. Design message send, history and receipt APIs.
2. Implement deduplication using a client message ID and monotonic room sequence.
3. Explain online presence, offline replay, fan-out and group membership.
4. Discuss ordering scope, delivery guarantees, retention and multi-device synchronization.

## 3. Reference architecture

- WebSocket connection gateway
- Authentication and connection registry
- Conversation service and membership store
- Message ID and per-conversation sequence allocator
- Durable message store and event log
- Fan-out workers, push notifications and receipts

Separate control-plane responsibilities (configuration, metadata, routing, policy and deployment) from data-plane responsibilities (request processing, message delivery, media playback and storage). Each boundary needs an explicit owner, contract, timeout and failure behavior.

## 4. End-to-end API and flow

`WebSocket send → authenticate member → dedupe client_message_id → allocate per-room sequence → persist → fan out → record delivered/read receipts`

For a real design, specify request/response schemas, authentication, authorization, idempotency, pagination, error semantics and backward-compatible versioning. Instrument each hop with a correlation ID.

## 5. Architecture trade-offs

1. Ordering is typically guaranteed per conversation, not globally across all chats.

2. Fan-out-on-write reduces read-time work but is expensive for very large groups; fan-out-on-read shifts cost to reads.

3. WebSockets support bidirectional low-latency communication but need heartbeat, reconnect and connection draining.

4. A delivered receipt means accepted by a device; a read receipt is a separate user action.

## 6. Capacity and sample-data notes

room-7: client-msg-A → seq 1; client-msg-B → seq 2; redelivery of client-msg-A returns seq 1 rather than creating a duplicate.

Use explicit assumptions. Separate hard requirements (security, access policy, data integrity and legal constraints) from optimization goals (cost, latency, throughput and storage efficiency). A design should state what it does when a hard constraint cannot be met.

## 7. Files and implementation details

| File | Purpose |
|---|---|
| `day_118_chat_system.py` | Python 3 model with named functions and validation. |
| `day_118_chat_system.js` | Node.js implementation using native APIs and collections. |
| `day_118_chat_system.cpp` | C++17 model using typed structs and standard library containers. |
| `day_118_chat_system.java` | Java 17 implementation using records, classes and collections. |
| `day_118_chat_system.sql` | PostgreSQL schema, uniqueness/check constraints, sample data and queries. |
| `README.md` | This architecture guide, run instructions, tests and design-review prompts. |

The four source implementations are independent, deterministic demonstrations. They do not deploy cloud infrastructure, open network ports, contact a model provider or expose a public service.

## 8. Execution

```bash
python day_118_chat_system.py
node day_118_chat_system.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_chat_system.cpp -o day_demo
./day_demo
javac day_118_chat_system.java
java day_118_chat_system
```

Requirements: Python 3.10+, Node.js 18+, C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL script in an isolated learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_118_chat_system.sql
```

## 9. Complexity and scaling

O(1) average idempotency lookup and O(log M) ordered index insert for M messages in a conversation. Fan-out-on-write costs O(G) per message for group size G.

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
