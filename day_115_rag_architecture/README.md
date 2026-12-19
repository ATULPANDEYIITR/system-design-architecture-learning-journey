# Day 115: RAG Architecture

**Level:** Expert  
**Module:** Modern Architecture  
**Roadmap focus:** Document ingestion, chunking, embeddings, vector databases, hybrid retrieval, reranking, grounded generation and citations.

## 1. Problem statement

An LLM cannot reliably answer from private or changing organizational knowledge using its training alone. RAG retrieves relevant source passages at query time and ties generated answers to evidence.

The goal is to make the key architectural invariant executable in a small, deterministic example. Sample records are synthetic; the programs do not connect to a live broker, data warehouse, model endpoint or vector database.

## 2. Learning objectives

1. Explain offline ingestion and online retrieval paths.
2. Design chunking, metadata, embeddings and vector-index strategies.
3. Implement a deterministic lexical retrieval baseline and preserve source IDs.
4. Explain hybrid search, reranking, context packing and citation validation.

## 3. Reference architecture

- Document connectors and access metadata
- Parsing, normalization and chunking
- Embedding generation and versioned vector index
- Query rewrite and access-filtered retrieval
- Hybrid lexical/vector candidate merge and reranking
- Context packing, grounded generation and citation validation

Separate the data plane (events, records, model requests and payloads) from the control plane (schemas, scheduling, model routing and policy). Every boundary should define authentication, timeouts, error handling and ownership.

## 4. End-to-end flow

`ingest and chunk documents → embed and index → query embedding → retrieve authorized top-k chunks → rerank → assemble context → generate grounded answer with citations`

The example focuses on the central algorithm. A production service also requires service discovery, durable state, concurrency control, secrets management, metrics, tracing, alerting and a tested recovery procedure.

## 5. Design trade-offs

1. Small chunks improve precision but may lose context; large chunks preserve context but dilute relevance.

2. Vector search handles semantic similarity; lexical search is effective for exact identifiers and terms. Hybrid search combines both.

3. Reranking can improve top-k relevance at extra latency and cost.

4. RAG does not guarantee truth: enforce ACLs, freshness, source trust and citations.

## 6. Sample data

doc-hr-01|leave-policy|20 days annual leave; doc-it-02|vpn-guide|Use company VPN; doc-sec-03|incident-response|Report suspected credential exposure; doc-fin-04|expense-policy|Claims within 30 days

Use the sample to test the normal case, boundary conditions and failures. Before changing a value, predict the expected behavior and then compare the result.

## 7. File guide

| File | Purpose |
|---|---|
| `day_115_rag_architecture.py` | Python reference implementation with reusable methods and validation. |
| `day_115_rag_architecture.js` | Node.js implementation using native collections and functions. |
| `day_115_rag_architecture.cpp` | C++17 implementation with typed structures and standard containers. |
| `day_115_rag_architecture.java` | Java 17 implementation using records/classes and typed collections. |
| `day_115_rag_architecture.sql` | PostgreSQL schema, constraints, sample data and query examples. |
| `README.md` | Architecture, design choices, execution guide, testing and review questions. |

The four programs implement the same teaching scenario in different languages. They are not drop-in production components.

## 8. Run instructions

```bash
python day_115_rag_architecture.py
node day_115_rag_architecture.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_rag_architecture.cpp -o day_demo
./day_demo
javac day_115_rag_architecture.java
java day_115_rag_architecture
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL exercise in a disposable database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_115_rag_architecture.sql
```

## 9. Complexity and scale

Ingestion is O(D×C) for D documents and C average chunks. Brute-force vector similarity is O(N×d); approximate-nearest-neighbor indexes trade recall against latency and memory.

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
