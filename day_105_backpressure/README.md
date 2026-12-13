# BACKPRESSURE: CONTROLLING OVERLOADED SYSTEMS

## 1. Project Overview

This project demonstrates backpressure, a technique used to prevent overloaded systems from accepting more work than they can process.

Backpressure protects applications, services, databases, message brokers, and distributed systems from excessive incoming workloads.

The project implements a bounded queue with admission control and workload processing.

Six independent deliverables are provided:

1. Python implementation
2. JavaScript implementation
3. C++17 implementation
4. Java 17 implementation
5. PostgreSQL implementation
6. Technical documentation

All five implementations solve the same underlying problem.

## 2. Problem Statement

Consider a system receiving 15 requests per processing interval.

The system can process only 10 requests per interval.

Without backpressure, incoming requests can accumulate faster than the system processes them.

This creates:

- Increasing queue sizes.
- Higher response times.
- Memory pressure.
- Resource exhaustion.
- Request timeouts.
- Potential service failures.

The solution is to introduce a bounded queue.

The system accepts requests only when sufficient queue capacity exists. Excess requests are rejected.

## 3. Core Architecture

The system contains three primary operations.

### A. Admission Control

Determine whether incoming work can enter the queue.

Available capacity:

    Available = Queue Capacity - Current Queue Size

Accepted workload:

    Accepted = min(Incoming, Available)

Rejected workload:

    Rejected = Incoming - Accepted

### B. Workload Processing

The consumer processes requests according to its service capacity.

    Processed = min(Current Queue Size, Service Rate)

Remaining queue:

    Queue = Queue Size - Processed

### C. Monitoring

The implementation tracks:

- Total incoming requests.
- Accepted requests.
- Processed requests.
- Rejected requests.
- Peak queue occupancy.
- Remaining workload.
- Rejection percentage.
- System status.

## 4. Default Configuration

| Parameter | Default Value |
|---|---:|
| Incoming requests per tick | 15 |
| Processing capacity per tick | 10 |
| Maximum queue capacity | 20 |
| Simulation duration | 10 ticks |

The queue is initially empty.

The system admits incoming requests before processing them during each tick.

The queue occupancy used for peak measurement is measured immediately after admission and before processing.

## 5. Expected Behavior

With the default configuration:

| Tick | Incoming | Accepted | Processed | Rejected | Queue After Processing |
|---|---:|---:|---:|---:|---:|
| 1 | 15 | 15 | 10 | 0 | 5 |
| 2 | 15 | 15 | 10 | 0 | 10 |
| 3 | 15 | 10 | 10 | 5 | 10 |
| 4 | 15 | 10 | 10 | 5 | 10 |
| 5 | 15 | 10 | 10 | 5 | 10 |
| 6 | 15 | 10 | 10 | 5 | 10 |
| 7 | 15 | 10 | 10 | 5 | 10 |
| 8 | 15 | 10 | 10 | 5 | 10 |
| 9 | 15 | 10 | 10 | 5 | 10 |
| 10 | 15 | 10 | 10 | 5 | 10 |

Expected final metrics:

| Metric | Result |
|---|---:|
| Total accepted | 110 |
| Total processed | 100 |
| Total rejected | 40 |
| Peak queue occupancy | 20 |
| Remaining workload | 10 |
| Rejection rate | 26.67% |
| System status | OVERLOADED |

## 6. Implementation Details

### Python

Features:
- Object-oriented backpressure controller.
- Dataclass-based metric tracking.
- Argument parsing with argparse.
- Input validation.
- Exception handling.
- Type annotations.

Execution:

    python backpressure.py

Custom configuration:

    python backpressure.py --arrivals 15 --service 10 --capacity 20 --ticks 10

### JavaScript

Features:
- ES6 classes.
- Private-by-convention state management.
- Safe integer validation.
- Command-line argument parsing.
- Structured metrics.
- Exception handling.

Execution:

    node backpressure.js

Custom configuration:

    node backpressure.js --arrivals 15 --service 10 --capacity 20 --ticks 10

Requirements:
- Node.js 18 or later.
- No external packages.

### C++17

Features:
- Object-oriented design.
- Strongly typed integer operations.
- Standard library algorithms.
- Overflow protection for metric accumulation.
- Structured exception handling.
- Command-line configuration.

Compile:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic backpressure.cpp -o backpressure

Run:

    ./backpressure

Custom configuration:

    ./backpressure --arrivals 15 --service 10 --capacity 20 --ticks 10

On Windows:

    .\backpressure.exe --arrivals 15 --service 10 --capacity 20 --ticks 10

### Java 17

Features:
- Object-oriented architecture.
- Encapsulated queue management.
- Long integer counters.
- Arithmetic overflow detection.
- HashMap-based configuration.
- Exception handling.
- Formatted execution reports.

Compile:

    javac BackpressureSimulator.java

Run:

    java BackpressureSimulator

Custom configuration:

    java BackpressureSimulator --arrivals 15 --service 10 --capacity 20 --ticks 10

Requirements:
- Java Development Kit 17.

### PostgreSQL

Features:
- Temporary configuration table.
- Temporary simulation result table.
- PL/pgSQL procedural execution.
- Bounded queue admission.
- Aggregate metric calculations.
- SQL constraints.
- Rejection-rate reporting.
- Transaction-based execution.

Execution:

    psql -U postgres -d postgres -f backpressure.sql

Modify the configuration row to change simulation parameters:

    INSERT INTO bp_config VALUES (15, 10, 20, 10);

The SQL script creates temporary tables, so its simulation results exist only within the current database session and transaction.

Run the script as a complete unit rather than executing its transaction sections separately.

## 7. Validation and Error Handling

All implementations validate the following conditions:

| Parameter | Validation |
|---|---|
| Incoming workload | Non-negative integer |
| Service rate | Non-negative integer |
| Queue capacity | Positive integer |
| Simulation ticks | Positive integer |
| Queue occupancy | Cannot exceed capacity |
| Accepted workload | Cannot exceed available capacity |
| Processed workload | Cannot exceed queue occupancy |

Additional safeguards:

- Invalid command-line arguments are rejected.
- Unknown arguments are rejected.
- Missing argument values are rejected.
- Numeric overflow is checked where applicable.
- Queue occupancy cannot become negative.
- Aggregate metrics are protected against overflow in the implementations that explicitly check counters.

## 8. Complexity Analysis

Let:

- T = Number of simulation ticks.
- A = Incoming workload per tick.
- C = Maximum queue capacity.

### Time Complexity

Each simulation tick performs a constant number of operations.

    O(T)

The total number of simulated requests does not determine the execution complexity because requests are represented as numerical workload counts rather than individually stored objects.

### Space Complexity

The Python, JavaScript, C++, and Java implementations maintain a fixed number of counters and a single queue-size value.

    O(1)

The PostgreSQL implementation stores one result row per simulation tick.

    O(T)

## 9. Backpressure Strategies

The project implements bounded buffering with rejection of excess incoming work.

Other production strategies include:

### A. Request Rejection

Reject new requests when queue capacity is exhausted.

Useful for:
- REST APIs.
- Database connection pools.
- Microservices.

### B. Request Throttling

Limit the rate at which clients submit requests.

Useful for:
- Public APIs.
- Rate-limited services.
- Multi-tenant platforms.

### C. Load Shedding

Discard low-priority work during overload.

Useful for:
- Real-time analytics.
- Streaming systems.
- High-volume event processing.

### D. Adaptive Concurrency

Dynamically adjust the number of concurrent requests based on observed latency and resource usage.

Useful for:
- Distributed services.
- High-throughput applications.
- Cloud infrastructure.

### E. Producer Flow Control

Signal producers to slow down when consumers cannot keep up.

Useful for:
- Reactive streams.
- Message brokers.
- Distributed event-processing systems.

## 10. Production Engineering Considerations

This simulation demonstrates the core admission-control principle. A production implementation requires further safeguards.

Important considerations:

1. Use bounded queues to control memory consumption.
2. Apply request timeouts and deadlines.
3. Use retry limits and exponential backoff with jitter.
4. Avoid retry storms during outages.
5. Implement priority-based admission when necessary.
6. Monitor queue depth and processing latency.
7. Introduce circuit breakers for failing dependencies.
8. Use load balancing across healthy consumers.
9. Ensure rejected requests have clearly defined client responses.
10. Apply concurrency limits to expensive operations.
11. Monitor CPU, memory, network, and database utilization.
12. Use graceful shutdown and controlled queue draining.
13. Ensure idempotency when clients retry requests.
14. Apply authentication and authorization before expensive processing.
15. Use distributed coordination when queue limits must be enforced across multiple instances.

For HTTP APIs, HTTP 429 (Too Many Requests) or HTTP 503 (Service Unavailable) may be appropriate depending on the failure condition and retry policy.

For distributed message processing, broker-level flow control and consumer acknowledgements can provide stronger delivery guarantees than immediate rejection.

## 11. Testing Scenarios

The following configurations can be used to test system behavior.

### Scenario 1: Stable System

    python backpressure.py --arrivals 5 --service 10 --capacity 20 --ticks 10

Expected:
- No rejected requests.
- Queue remains empty after each tick.
- All requests are processed.

### Scenario 2: Temporary Overload

    python backpressure.py --arrivals 15 --service 10 --capacity 20 --ticks 10

Expected:
- Queue fills.
- Excess requests are rejected.
- Queue occupancy remains bounded.

### Scenario 3: Severe Overload

    python backpressure.py --arrivals 100 --service 5 --capacity 10 --ticks 10

Expected:
- Queue reaches its maximum capacity.
- Most incoming requests are rejected.
- Processing remains within service capacity.

### Scenario 4: Zero Processing Capacity

    python backpressure.py --arrivals 10 --service 0 --capacity 20 --ticks 5

Expected:
- Queue fills.
- No requests are processed.
- Excess incoming requests are rejected.

### Scenario 5: Zero Incoming Workload

    python backpressure.py --arrivals 0 --service 10 --capacity 20 --ticks 5

Expected:
- No requests are accepted or rejected.
- Queue remains empty.
- System remains stable.

### Scenario 6: Invalid Configuration

    python backpressure.py --arrivals -5 --service 10 --capacity 20 --ticks 10

Expected:
- Input validation failure.
- Execution terminates with an error message.

## 12. Limitations

This implementation is a deterministic simulation rather than a production message-processing service.

It does not implement:
- Actual concurrent producers and consumers.
- Network communication.
- Persistent message storage.
- Distributed queue coordination.
- Individual request scheduling.
- Request priorities.
- Dynamic service-rate adjustment.
- Automatic retry mechanisms.
- Real-time CPU or memory monitoring.

These features can be added when integrating backpressure into an actual distributed application.

## 13. Learning Outcomes

After implementing this project, the developer should understand:

1. Why overloaded systems require admission control.
2. How bounded queues prevent unlimited workload accumulation.
3. How producers and consumers interact.
4. How processing capacity affects queue growth.
5. How to calculate accepted and rejected workloads.
6. How to monitor overload conditions.
7. How to implement backpressure across multiple programming languages.
8. How to use PostgreSQL for workload simulation and reporting.
9. How backpressure supports reliability in distributed systems.
10. How to distinguish basic queue management from production-grade flow control.

## 14. Conclusion

Backpressure is an important reliability mechanism for systems that receive work faster than they can process it.

The central principle is simple:

**Never allow incoming workload to exceed the resources available to handle it without applying an explicit control policy.**

This project provides five independent implementations of bounded queue admission and processing, establishing a foundation for more advanced distributed-system flow control.
