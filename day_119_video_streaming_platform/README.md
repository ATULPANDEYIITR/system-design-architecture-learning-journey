# Day 119: Design a Video Streaming Platform

**Level:** Expert  
**Module:** System Design Practice  
**Roadmap focus:** Video upload, transcoding, adaptive bitrate renditions, object storage, manifests, CDN distribution and playback analytics.

## 1. Problem statement

A user uploads a source video that must be validated, transcoded into multiple resolutions and bitrates, packaged into HLS/DASH manifests and distributed through a CDN for adaptive playback.

This repository exercise provides an executable architecture model using synthetic data. It is intentionally smaller than a production implementation, but the main algorithm, key invariants and important failure boundaries are represented in code.

## 2. Learning objectives

1. Design upload, processing, playback and metadata APIs.
2. Model a media processing state machine with legal transitions.
3. Choose an adaptive rendition using estimated bandwidth and device capability.
4. Explain CDN cache strategy, origin protection, transcoding queues and cost trade-offs.

## 3. Reference architecture

- Upload API and resumable object storage
- Metadata and media validation
- Transcoding job queue and worker fleet
- Rendition ladder and packaging (HLS/DASH)
- Origin object storage and CDN cache
- Playback session, telemetry and entitlement checks

Separate control-plane responsibilities (configuration, metadata, routing, policy and deployment) from data-plane responsibilities (request processing, message delivery, media playback and storage). Each boundary needs an explicit owner, contract, timeout and failure behavior.

## 4. End-to-end API and flow

`upload source → validate media/rights → enqueue transcode job → generate ABR renditions → package HLS/DASH → publish origin objects → CDN playback and telemetry`

For a real design, specify request/response schemas, authentication, authorization, idempotency, pagination, error semantics and backward-compatible versioning. Instrument each hop with a correlation ID.

## 5. Architecture trade-offs

1. Higher resolutions improve visual quality but increase storage, encoding and egress cost.

2. Adaptive bitrate should choose a sustainable rendition, leaving headroom for changing network quality.

3. Pre-transcoding popular content reduces startup delay but increases storage; just-in-time encoding shifts cost to playback time.

4. CDN caching reduces origin load but invalidation and signed URL expiry need careful design.

## 6. Capacity and sample-data notes

asset-44: UPLOADED → VALIDATED → QUEUED → TRANSCODING → PACKAGED → PUBLISHED; renditions 360p/800 kbps, 720p/2500 kbps, 1080p/5000 kbps.

Use explicit assumptions. Separate hard requirements (security, access policy, data integrity and legal constraints) from optimization goals (cost, latency, throughput and storage efficiency). A design should state what it does when a hard constraint cannot be met.

## 7. Files and implementation details

| File | Purpose |
|---|---|
| `day_119_video_streaming_platform.py` | Python 3 model with named functions and validation. |
| `day_119_video_streaming_platform.js` | Node.js implementation using native APIs and collections. |
| `day_119_video_streaming_platform.cpp` | C++17 model using typed structs and standard library containers. |
| `day_119_video_streaming_platform.java` | Java 17 implementation using records, classes and collections. |
| `day_119_video_streaming_platform.sql` | PostgreSQL schema, uniqueness/check constraints, sample data and queries. |
| `README.md` | This architecture guide, run instructions, tests and design-review prompts. |

The four source implementations are independent, deterministic demonstrations. They do not deploy cloud infrastructure, open network ports, contact a model provider or expose a public service.

## 8. Execution

```bash
python day_119_video_streaming_platform.py
node day_119_video_streaming_platform.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_119_video_streaming_platform.cpp -o day_demo
./day_demo
javac day_119_video_streaming_platform.java
java day_119_video_streaming_platform
```

Requirements: Python 3.10+, Node.js 18+, C++17 compiler, Java 17+ and PostgreSQL 14+.

Run the SQL script in an isolated learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_119_video_streaming_platform.sql
```

## 9. Complexity and scaling

Transcoding work is proportional to source duration × number of renditions × encoding complexity. Playback manifest selection is O(R) for R renditions; CDN cache hit ratio is a major driver of origin bandwidth.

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
