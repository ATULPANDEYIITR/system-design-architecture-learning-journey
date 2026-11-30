# Distributed Tracing: Trace IDs, Spans, and Request Tracing

## 1. Technical Overview

Distributed tracing is an observability technique used to follow a request as it travels across multiple services, processes, and infrastructure components.

A distributed application may contain an API gateway, authentication service, order service, inventory service, payment service, and database service. A single user request can trigger operations across all these components.

Traditional application logs record individual events. Distributed tracing connects related operations through trace identifiers and parent-child span relationships.

The implementations demonstrate request instrumentation, trace context propagation, span lifecycle management, sampling, exception handling, performance measurement, and trace storage.

## 2. Core Terminology

### 2.1 Trace

A trace represents the complete execution path of one distributed request.

A trace contains one or more spans. Each span represents an individual operation.

A trace is identified by a Trace ID.

Example:

- Trace ID: `aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa`
- Root operation: `POST /api/orders`
- Child operation: `order.create`
- Child operation: `inventory.reserve`
- Child operation: `payment.authorize`

All these operations belong to the same trace.

### 2.2 Trace ID

A Trace ID uniquely identifies a distributed request.

The W3C Trace Context format uses a 128-bit identifier represented by 32 hexadecimal characters.

Example:

`aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa`

The Trace ID remains consistent as the request moves between participating services.

A Trace ID must not contain only zeroes.

### 2.3 Span

A span represents a specific operation within a trace.

Examples include:

- HTTP server request
- HTTP client request
- Database query
- Inventory reservation
- Payment authorization
- Message processing

A span contains:

| Field | Description |
|---|---|
| Trace ID | Identifies the complete trace |
| Span ID | Identifies the individual operation |
| Parent Span ID | Identifies the immediate parent operation |
| Operation name | Describes the operation |
| Start time | Records when execution began |
| End time | Records when execution finished |
| Duration | Measures operation latency |
| Attributes | Store operation metadata |
| Events | Record significant occurrences |
| Status | Represents the operation outcome |

Each span has a unique Span ID within its trace.

### 2.4 Root Span

The root span represents the initial operation in a trace.

It has no parent span.

For an incoming HTTP request, the root span normally represents the server-side request operation when no valid remote parent exists.

### 2.5 Child Span

A child span represents an operation initiated by another span.

For example:

- `order.create` is the parent.
- `inventory.reserve` is a child.
- `payment.authorize` is another child.

Child spans share the same Trace ID as their parent.

### 2.6 Span Attributes

Attributes are key-value pairs that describe an operation.

Examples:

| Attribute | Value |
|---|---|
| `service.name` | order-service |
| `http.request.method` | POST |
| `http.route` | /api/orders |
| `order.id` | ORD-1001 |
| `inventory.operation` | reserve |

Attributes support filtering, searching, grouping, and performance analysis.

Sensitive information such as passwords, authentication tokens, payment credentials, and personal information should not be recorded.

### 2.7 Span Events

Events represent significant occurrences during a span.

Examples:

- Request accepted
- Inventory reserved
- Payment authorized
- Database transaction committed
- Exception generated

An event has a name, timestamp, and optional attributes.

### 2.8 Span Status

Three common span statuses are:

| Status | Meaning |
|---|---|
| UNSET | No explicit status has been assigned |
| OK | Operation completed successfully |
| ERROR | Operation encountered an error |

An exception should be recorded with appropriate diagnostic information.

## 3. Distributed Request Architecture

Consider an e-commerce application.

A customer submits an order. The API gateway forwards the request to the order service. The order service communicates with inventory and payment services.

Request flow:

Client  
→ API Gateway  
→ Order Service  
→ Inventory Service  
→ Payment Service  
→ Response

The corresponding trace structure is:

Trace ID: One identifier shared by all operations.

Root span:
- `http.server.request`

Child spans:
- `order.create`

Nested child spans:
- `inventory.reserve`
- `payment.authorize`

The trace provides a connected representation of the request lifecycle.

## 4. Trace ID and Span ID Distinction

These identifiers serve different purposes.

| Characteristic | Trace ID | Span ID |
|---|---|---|
| Purpose | Identifies a complete request | Identifies one operation |
| Size | 128 bits | 64 bits |
| Hexadecimal length | 32 characters | 16 characters |
| Shared across services | Yes | No |
| Parent relationship | No parent relationship | References a parent span |
| Uniqueness | Across traces | Within a trace |

A trace can contain hundreds or thousands of spans while retaining one Trace ID.

## 5. Context Propagation

Context propagation transfers trace information between services.

Without propagation, each service might generate an independent trace. The complete request execution path would become difficult to reconstruct.

The implementations use the W3C Trace Context `traceparent` header.

Its format is:

`00-{trace-id}-{parent-id}-{trace-flags}`

Example:

`00-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-1111111111111111-01`

Components:

| Component | Description |
|---|---|
| `00` | Trace Context version |
| Trace ID | 128-bit trace identifier |
| Parent ID | Current operation's span identifier |
| Flags | Sampling information |

The sampled flag is represented by the least significant bit.

A value of `01` indicates that the trace is sampled.

A value of `00` indicates that it is not sampled.

### 5.1 Context Injection

Injection adds tracing information to outgoing requests.

The calling service places the current span context into the outgoing request headers.

### 5.2 Context Extraction

Extraction reads the incoming tracing header.

The receiving service creates a new span using:

- The incoming Trace ID
- The incoming parent Span ID
- The incoming trace flags

The receiving operation generates its own Span ID.

### 5.3 Remote Parent Relationships

The incoming parent span may belong to another process or service.

The receiving service must not replace the incoming Trace ID with a new identifier.

It creates a child span using the extracted context.

## 6. Span Lifecycle

A typical span lifecycle contains these stages:

1. Generate or extract the parent context.
2. Create a new Span ID.
3. Establish the parent-child relationship.
4. Record the start timestamp.
5. Collect attributes.
6. Record significant events.
7. Capture exceptions where applicable.
8. Record the end timestamp.
9. Calculate duration.
10. Export the completed span.

A completed span should not be reopened or have its duration modified.

Monotonic clocks are preferable for measuring durations because wall-clock time can change during execution.

The Python implementation uses `time.time_ns()` for stored timestamps and elapsed-time calculation. The C++, Java, and JavaScript implementations use monotonic clocks for duration measurement.

## 7. Sampling

Distributed tracing can produce a large volume of telemetry.

Sampling determines which traces are recorded.

The implementations include probability-based sampling.

For example, a sampling rate of 0.25 means that approximately 25% of newly initiated traces are selected.

| Sampling Rate | Expected Selection |
|---|---:|
| 0.00 | 0% |
| 0.10 | 10% |
| 0.25 | 25% |
| 0.50 | 50% |
| 1.00 | 100% |

Sampling decisions should normally be consistent across services participating in the same trace.

A downstream service should respect the incoming sampled flag rather than independently sampling an already established trace.

Production environments may use additional policies:

- Probability sampling
- Rate-limited sampling
- Parent-based sampling
- Error-aware sampling
- Latency-aware sampling
- Tail-based sampling

Tail-based sampling evaluates completed traces before deciding which traces to retain. It requires buffering or a suitable centralized collection architecture.

## 8. Request Latency and Performance Analysis

Distributed tracing helps identify where a request spends its execution time.

Consider this example:

| Operation | Duration |
|---|---:|
| API Gateway | 150 ms |
| Order Service | 125 ms |
| Inventory Service | 30 ms |
| Payment Service | 50 ms |

The root request duration is not necessarily the sum of every span duration.

Child spans can execute concurrently, and parent spans often include time spent waiting for child operations.

A useful performance investigation examines:

- Root request duration
- Individual service latency
- Database operation latency
- External API latency
- Error frequency
- Slow spans
- P95 and P99 latency
- Parent-child relationships

The PostgreSQL implementation includes a service performance view with average latency, maximum latency, error counts, and P95 latency.

## 9. Implementation Architecture

### 9.1 Python

The Python implementation models a tracing library using standard-library components.

| Component | Responsibility |
|---|---|
| `SpanContext` | Trace identity and propagation |
| `Span` | Operation lifecycle |
| `Sampler` | Trace selection |
| `TraceExporter` | Trace collection and JSON persistence |
| `Tracer` | Span creation and hierarchy |
| `OrderService` | Request workflow |

The implementation uses:

- Dataclasses
- Enumerations
- Context managers
- Thread-local state
- UUID generation
- JSON serialization
- Exception handling
- Assertions

The context manager ensures that completed spans are exported even when an operation raises an exception.

### 9.2 JavaScript

The JavaScript implementation uses asynchronous programming to model distributed service execution.

Its main components are:

- `SpanContext`
- `Span`
- `TraceExporter`
- `Tracer`
- `InventoryService`
- `PaymentService`
- `OrderService`

`AsyncLocalStorage` maintains request context across asynchronous operations.

`Promise.all()` demonstrates concurrent service operations.

The implementation also demonstrates how trace context can be injected into and extracted from request headers.

The asynchronous execution model is particularly relevant to Node.js applications.

### 9.3 C++17

The C++ implementation provides a domain-oriented tracing engine.

Its main components are:

- `IdGenerator`
- `SpanContext`
- `Span`
- `TraceExporter`
- `Tracer`
- `InventoryService`
- `PaymentService`
- `OrderService`

STL containers store attributes, events, and exported spans.

`std::chrono::steady_clock` measures operation durations.

`std::shared_ptr` manages span ownership between service operations and the exporter.

The implementation separates identifier generation, span lifecycle management, context propagation, and service instrumentation.

### 9.4 Java 17

The Java implementation uses enterprise-oriented domain types.

Its principal components are:

- `SpanContext` record
- `SpanEvent` record
- `SamplingPolicy` interface
- `ProbabilitySampler`
- `Span`
- `TraceExporter`
- `Tracer`
- `InventoryService`
- `PaymentService`
- `OrderService`

Immutable records represent context and event information.

`ThreadLocal` maintains the active span stack for synchronous execution.

`CopyOnWriteArrayList` supports concurrent export collection.

The implementation includes exception handling, validation, trace lookup, and JSON persistence.

For asynchronous enterprise applications, request context must also be propagated explicitly through executor tasks and reactive execution pipelines. Thread-local state alone does not automatically cross arbitrary thread boundaries.

### 9.5 PostgreSQL

The database implementation provides relational storage for distributed tracing information.

Its principal entities are:

| Table | Responsibility |
|---|---|
| `services` | Registered application services |
| `traces` | Complete distributed requests |
| `spans` | Individual operations |
| `span_attributes` | Operation metadata |
| `span_events` | Significant execution events |
| `propagation_records` | Context propagation history |
| `sampling_policies` | Service sampling configuration |

The database uses primary keys, foreign keys, check constraints, triggers, indexes, views, recursive CTEs, and PL/pgSQL functions.

The `trace_tree` view reconstructs the parent-child hierarchy.

The `service_performance` view aggregates operation latency and error statistics.

The `complete_trace()` function validates trace completion and prevents a trace from being marked complete while spans remain active.

## 10. Important Database Relationships

The relational model follows this structure:

Services  
→ Traces  
→ Spans  
→ Span Attributes  
→ Span Events

Spans also contain self-referencing parent relationships.

The relationship between parent and child spans is enforced using a composite foreign key containing the Trace ID and Parent Span ID.

This prevents a child span from referencing a parent belonging to another trace.

A partial unique index ensures that a trace has no more than one root span.

## 11. Error Handling and Failure Conditions

Distributed tracing must represent incomplete and failed operations accurately.

Important failure conditions include:

| Failure | Required Handling |
|---|---|
| Malformed traceparent | Reject the invalid context |
| Zero Trace ID | Reject the identifier |
| Zero Span ID | Reject the identifier |
| Missing parent span | Prevent invalid hierarchy |
| Duplicate span completion | Reject repeated completion |
| Service exception | Record span error |
| Sampling disabled | Avoid exporting the trace |
| Unfinished span | Keep trace incomplete |
| Export failure | Report telemetry delivery failure |
| Context loss | Investigate propagation boundaries |

An important operational distinction is that a tracing failure should not normally cause the underlying business request to fail.

Production tracing systems should use bounded buffering, exporter timeouts, retry limits, and appropriate failure isolation.

## 12. Security Considerations

Distributed tracing data can expose application architecture and operational information.

Security controls should include:

- Validate incoming trace context.
- Avoid recording authentication tokens.
- Remove passwords and payment credentials from attributes.
- Restrict access to trace storage.
- Apply retention policies.
- Encrypt telemetry in transit.
- Control access to exported trace files.
- Limit attribute and event sizes.
- Avoid untrusted high-cardinality identifiers as metric labels.
- Apply appropriate sampling and resource limits.

Trace IDs are correlation identifiers, not authentication credentials.

A valid Trace ID does not establish the identity or authorization of a request.

## 13. Performance Considerations

Instrumentation introduces processing overhead.

Important considerations include:

**Identifier generation:** Generate identifiers efficiently and use a cryptographically secure random generator in production.

**Sampling:** Reduce unnecessary telemetry collection while preserving important diagnostic information.

**Attribute cardinality:** Avoid uncontrolled numbers of unique attribute values.

**Span volume:** Keep instrumentation focused on meaningful operations.

**Exporter buffering:** Use bounded queues and batch transmission.

**Storage indexing:** Index Trace IDs, Span IDs, service identifiers, and timestamps.

**Retention:** Expire old traces according to operational and compliance requirements.

**Concurrency:** Ensure that active context is correctly associated with the request execution rather than shared indiscriminately between unrelated requests.

## 14. Practical Execution

### Python

Run:

`python distributed_tracing.py`

Output:

- Distributed request execution
- Trace and span identifiers
- Parent-child relationships
- Span duration
- Span status
- `traces.json`

### JavaScript

Run:

`node distributed-tracing.js`

Output:

- Asynchronous service execution
- Context propagation
- Recorded spans
- `javascript-traces.json`

### C++17

Compile:

`g++ -std=c++17 -O2 distributed_tracing.cpp -o distributed_tracing`

Run:

`./distributed_tracing`

The program reports the trace hierarchy and validates W3C trace context.

### Java 17

Compile:

`javac DistributedTracing.java`

Run:

`java DistributedTracing`

The program generates the enterprise request trace and exports `java-traces.json`.

### PostgreSQL

Execute the SQL script using PostgreSQL 15 or later.

The script creates the observability schema, registers services, inserts successful and failed traces, reconstructs span hierarchies, and generates performance reports.

The database script is designed for an empty `observability` schema. Its enum and table creation statements are not intended to be rerun unchanged against an already populated schema.

## 15. Limitations of the Demonstrations

These implementations are educational tracing engines, not complete production telemetry platforms.

They demonstrate tracing concepts and local span management but do not implement:

- A production OTLP exporter
- A distributed collector
- Persistent distributed context storage
- Cross-process network communication
- Tail-based sampling infrastructure
- Automatic HTTP instrumentation
- Automatic database instrumentation
- Complete W3C Trace Context version negotiation
- Production-grade trace retention and access control

The SQL model stores trace records and supports hierarchy reconstruction, but it is not a substitute for a dedicated high-volume trace backend.

A production implementation should also distinguish between a trace being successfully recorded and its telemetry being successfully delivered to an observability backend.

## 16. Key Technical Distinctions

| Concept | Primary Responsibility |
|---|---|
| Distributed Tracing | Connects operations across services |
| Trace ID | Identifies the complete request |
| Span ID | Identifies one operation |
| Parent Span ID | Connects operations hierarchically |
| Span Attributes | Describe operation properties |
| Span Events | Record significant occurrences |
| Context Propagation | Transfers trace context between services |
| Sampling | Controls trace collection |
| Trace Exporting | Transfers collected telemetry to storage |
| Trace Analysis | Identifies latency, failures, and service dependencies |

The central technical principle is that a distributed request retains one trace identity while each participating operation creates its own span identity. Parent-child relationships and context propagation make it possible to reconstruct the complete request execution path.
