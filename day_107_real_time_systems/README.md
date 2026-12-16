# Real-Time Event Streaming Hub

## 1. Project overview

This project demonstrates the fundamental architecture of real-time communication systems using WebSockets, Server-Sent Events (SSE), and event streaming.

The application implements an event streaming hub that distributes events to multiple subscribers. It demonstrates event publishing, message broadcasting, subscriber management, event replay, heartbeat messages, and bounded queues.

The same underlying functionality is implemented independently in five technologies:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

The implementations use native language features and standard libraries wherever possible.

## 2. Problem statement

Traditional HTTP request-response communication requires clients to repeatedly request information from servers.

This creates unnecessary network traffic and increases the delay between an event occurring and a client receiving the information.

Real-time systems address this problem through persistent communication and event-driven architectures.

The application addresses the following requirements:

- Publish events as soon as they become available.
- Distribute events to multiple connected subscribers.
- Support WebSocket-style bidirectional messaging.
- Format events using the Server-Sent Events protocol.
- Maintain unique event identifiers.
- Support reconnecting clients through event replay.
- Prevent slow subscribers from consuming unlimited memory.
- Detect disconnected subscribers.
- Provide heartbeat messages.
- Maintain event history and operational statistics.

## 3. System architecture

The application follows a publish-subscribe architecture.

### Main components

**Event publisher**

Creates events containing an identifier, event type, payload, and timestamp.

**Event streaming hub**

Maintains event history and distributes new events to registered subscribers.

**WebSocket subscriber**

Receives JSON-formatted event messages. A production WebSocket connection can also support messages from the client to the server.

**SSE subscriber**

Receives events formatted according to the Server-Sent Events message structure.

**Event history**

Stores previously published events and supports replay after a particular event identifier.

**Subscriber queue**

Maintains a bounded queue for each subscriber to control memory usage when clients consume messages slowly.

**PostgreSQL persistence layer**

Stores events and provides notification signaling through PostgreSQL LISTEN and NOTIFY.

## 4. Communication protocols

### WebSockets

WebSockets establish a persistent, full-duplex communication channel between clients and servers.

Both sides can send messages without initiating a new HTTP request.

Typical applications include:

- Real-time dashboards.
- Multiplayer applications.
- Collaborative editing.
- Trading interfaces.
- Live monitoring.
- Messaging platforms.

The project demonstrates the JSON message envelope used by a WebSocket application. It does not implement the WebSocket handshake, frame encoding, or network transport.

A production implementation can use the WebSocket APIs available in Node.js libraries or the Java WebSocket API.

### Server-Sent Events

SSE provides a persistent HTTP connection through which servers transmit events to clients.

Unlike WebSockets, SSE is primarily a server-to-client communication mechanism.

An SSE message follows this structure:

    id: 1
    event: system.status
    data: {"status":"online"}

The empty line after the data field terminates the event.

Important SSE fields:

- `id`: Unique event identifier.
- `event`: Event category.
- `data`: Event payload.
- `retry`: Optional reconnection interval.
- `:`: Comment field, commonly used for heartbeats.

Browsers support SSE through the EventSource API.

### Streaming

Streaming enables continuous delivery and processing of data without requiring the entire dataset to be generated or transferred first.

The application uses an event-driven publishing model.

Each event is distributed independently, allowing subscribers to consume messages as they become available.

## 5. Event message structure

Every event contains four primary attributes:

| Attribute | Description |
|---|---|
| id | Unique event identifier |
| type | Event category |
| data | JSON event payload |
| timestamp | Event creation time |

Example:

    {
      "id": 1,
      "type": "sensor.temperature",
      "data": {
        "value": 26.5,
        "unit": "C"
      },
      "timestamp": "2026-12-16T07:00:00Z"
    }

Event identifiers allow subscribers to identify previously processed events and request subsequent events after reconnecting.

## 6. Implementation details

### Python

The Python implementation uses:

- Dataclasses for event representation.
- Deque for bounded subscriber queues.
- RLock for synchronized access.
- UUID for subscriber identification.
- JSON serialization for message generation.
- Logging for operational monitoring.

The implementation uses an in-memory event broker.

### JavaScript

The JavaScript implementation uses:

- ES6 classes.
- Map for subscriber management.
- Array-based queues.
- UUID generation through Node.js crypto.
- JSON serialization.
- Buffer.byteLength for UTF-8 payload validation.

It runs directly using Node.js without external packages.

### C++17

The C++ implementation uses:

- Classes and structures.
- STL deque for event queues.
- STL map for subscriber management.
- Vector for event replay.
- String streams for message formatting.
- Explicit input validation.
- Exception-based error handling.

The implementation avoids unnecessary external dependencies.

### Java 17

The Java implementation uses:

- Object-oriented design.
- ArrayDeque for bounded queues.
- LinkedHashMap for subscriber management.
- UUID for unique subscriber identifiers.
- Instant for timestamps.
- Synchronized methods for thread-safe hub operations.
- Standard Java collections.

JSON serialization is implemented using native Java functionality.

### PostgreSQL

The database implementation provides:

- Persistent event storage.
- Sequence-based event identifiers.
- JSONB payload storage.
- Subscriber registration.
- Event replay functions.
- WebSocket-compatible message envelopes.
- SSE message formatting.
- LISTEN and NOTIFY integration.
- Event indexing.
- Operational statistics.

The PostgreSQL implementation acts as the persistent event store rather than a complete WebSocket or HTTP server.

## 7. Execution instructions

### Python

Save the implementation as `streaming_hub.py`.

Execute:

    python streaming_hub.py

Requirements:

- Python 3.10 or newer.
- No external dependencies.

### JavaScript

Save the implementation as `streaming_hub.js`.

Execute:

    node streaming_hub.js

Requirements:

- Node.js 18 or newer.
- No external dependencies.

### C++17

Save the implementation as `main.cpp`.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic main.cpp -o streaming_hub

Execute on Linux:

    ./streaming_hub

Execute on Windows:

    .\streaming_hub.exe

Requirements:

- C++17-compatible compiler.

### Java 17

Save the implementation as `RealTimeStreamingHub.java`.

Compile:

    javac RealTimeStreamingHub.java

Execute:

    java RealTimeStreamingHub

Requirements:

- Java Development Kit 17 or newer.

### PostgreSQL

Create a database:

    createdb -U postgres streaming_db

Execute the SQL script:

    psql -U postgres -d streaming_db -f streaming_hub.sql

The PostgreSQL installation script creates the schema, tables, indexes, functions, triggers, and sample records.

The `pgcrypto` extension must be available for the `gen_random_uuid()` function if it is not already provided by the PostgreSQL installation.

## 8. Input validation and security

The implementations incorporate several validation measures.

### Event validation

- Event types cannot be empty.
- Event types have a maximum length of 100 characters.
- Payloads must be JSON-compatible objects.
- Payload size cannot exceed 64 KB.
- Invalid subscriber protocols are rejected.
- Invalid event cursors are rejected.

### Memory management

Subscriber queues have a fixed maximum capacity of 100 events.

When a queue becomes full, the oldest event is discarded before a new event is inserted.

This prevents unbounded queue growth.

The application tracks discarded events.

### Database security

The PostgreSQL implementation uses parameterized function arguments and database-side validation.

Production deployments should also implement:

- Role-based database access.
- TLS encryption.
- Authentication and authorization.
- Per-client connection limits.
- Rate limiting.
- Network access restrictions.
- Audit logging.
- Retention policies.
- Payload schema validation.

Do not expose unrestricted database write access to external streaming clients.

### Production considerations

The language implementations are in-memory demonstrations.

They do not implement actual network listeners, WebSocket handshakes, WebSocket frame parsing, HTTP response streaming, or browser connections.

For production deployment, add a transport layer using an appropriate WebSocket or HTTP streaming server.

The PostgreSQL implementation provides persistence and notification signaling, but LISTEN/NOTIFY is not a replacement for a durable message broker.

## 9. Testing and validation

The following scenarios should be tested:

| Test | Expected result |
|---|---|
| Valid event publishing | Event successfully created |
| Empty event type | Validation error |
| Oversized payload | Payload rejected |
| Invalid protocol | Subscription rejected |
| Multiple subscribers | Event delivered to each subscriber |
| Subscriber disconnection | Subscriber removed |
| Event replay | Events after the cursor returned |
| Empty subscriber queue | No event returned |
| Full subscriber queue | Oldest event discarded |
| Heartbeat generation | Valid heartbeat message returned |
| Statistics request | Current operational statistics returned |
| Invalid event cursor | Validation error |

Additional production tests should cover concurrent publishing, network failures, reconnect behavior, message duplication, and slow consumers.

## 10. Complexity analysis

Let:

- N = Number of active subscribers.
- H = Number of events in retained history.
- Q = Maximum subscriber queue capacity.
- P = Event payload size.

| Operation | Time complexity |
|---|---|
| Publish event | O(N + P) |
| Subscribe | O(1) average |
| Unsubscribe | O(1) average |
| Consume event | O(1) |
| Event replay | O(H) |
| Heartbeat generation | O(1) |
| Statistics | O(N) |

Memory complexity:

- Event history: O(H).
- Subscriber queues: O(N × Q).
- Subscriber registry: O(N).

Total in-memory storage complexity:

    O(H + N × Q)

The PostgreSQL indexes support efficient event lookup and filtering. Event replay by primary-key identifier can use the event ID index.

## 11. Performance optimization

The implementation uses several techniques to control resource consumption.

1. Bounded event history prevents unlimited historical memory growth.
2. Bounded subscriber queues prevent slow consumers from exhausting memory.
3. Sequence-based identifiers avoid expensive identifier searches.
4. JSONB indexing supports structured event queries.
5. Event notification messages contain identifiers rather than complete payloads.
6. Event replay uses indexed event identifiers.
7. Subscriber lookup uses hash-based or ordered associative collections, depending on the language.

For high-throughput production systems, consider asynchronous I/O, batching, connection pooling, horizontal scaling, and dedicated message brokers.

## 12. Real-world applications

The architecture can be extended to support:

- Industrial IoT monitoring.
- Real-time cybersecurity alerts.
- Financial market data streaming.
- Cloud infrastructure monitoring.
- Distributed application logs.
- Smart building monitoring.
- Live analytics dashboards.
- Real-time research data collection.
- Operational control systems.
- Collaborative applications.

## 13. Technical limitations

This project demonstrates the event distribution and message formatting layers, not a complete production streaming server.

The following capabilities require additional transport and infrastructure components:

- Actual WebSocket connections.
- WebSocket handshake and frame protocol.
- HTTP SSE endpoints.
- Browser-based EventSource clients.
- Client authentication.
- TLS configuration.
- Distributed event delivery.
- Durable delivery acknowledgements.
- Exactly-once processing guarantees.
- Cross-server subscriber coordination.

For production systems, a practical architecture can combine:

- WebSockets for bidirectional communication.
- SSE for server-to-client streaming.
- PostgreSQL for persistent event storage.
- Redis Streams, Apache Kafka, or another message broker for distributed event processing.
- Authentication and authorization middleware.
- Monitoring and observability infrastructure.

## 14. Learning outcomes

After completing this project, developers should understand:

1. Real-time communication fundamentals.
2. Differences between WebSockets and SSE.
3. Publish-subscribe architecture.
4. Event-driven application design.
5. Persistent event identifiers.
6. Event replay and reconnection concepts.
7. Backpressure and bounded queues.
8. Thread-safe subscriber management.
9. JSON-based event serialization.
10. PostgreSQL LISTEN and NOTIFY.
11. Real-time system performance considerations.
12. Security requirements for streaming applications.

The project provides a common foundation for building real-time monitoring platforms, event-driven services, and distributed streaming applications.
