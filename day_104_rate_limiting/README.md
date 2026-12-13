# Rate Limiting System

## 1. Project Overview

This project implements three widely used rate-limiting algorithms:

1. Token Bucket
2. Leaky Bucket
3. Sliding Window

The implementations are available in:

- Python 3
- JavaScript (Node.js)
- C++17
- Java 17
- PostgreSQL

All five implementations solve the same underlying problem: controlling
the number and frequency of incoming requests to a system.

The project demonstrates request throttling, traffic management,
resource protection, and API abuse prevention.

## 2. Problem Statement

Applications expose APIs and services that receive requests from
multiple clients.

Unrestricted incoming traffic can cause:

- Server overload.
- Excessive CPU and memory consumption.
- Database connection exhaustion.
- Increased response latency.
- Denial-of-service conditions.
- Unfair resource allocation.
- Uncontrolled API consumption.

A rate limiter determines whether an incoming request should be
accepted or rejected according to a configured policy.

The system maintains state between requests and evaluates each
request using its timestamp.

## 3. System Configuration

The implementations use four common configuration parameters.

| Parameter | Description |
|---|---|
| algorithm | token, leaky, or sliding |
| capacity | Maximum bucket capacity or allowed requests |
| window_ms | Sliding window duration in milliseconds |
| rate | Refill or leakage rate in requests per second |

Request timestamps are supplied in milliseconds.

Timestamps must be non-negative and non-decreasing for each limiter.

### Example Configuration

- Algorithm: token
- Capacity: 10
- Window: 5000 milliseconds
- Rate: 2 requests per second

The token bucket starts with 10 tokens and replenishes at
2 tokens per second.

The window parameter is used by the sliding-window algorithm.
The rate parameter is used by the token and leaky bucket algorithms.

## 4. Algorithm 1: Token Bucket

### Working Principle

The token bucket algorithm maintains a virtual container
containing a limited number of tokens.

Each incoming request requires one token.

The bucket receives new tokens continuously at a configured rate.

When a request arrives:

1. Calculate the elapsed time.
2. Refill tokens according to the configured rate.
3. Restrict the token count to the maximum capacity.
4. Check whether at least one token is available.
5. Accept the request and consume one token.
6. Reject the request if insufficient tokens exist.

### Mathematical Model

Let:

- B = Bucket capacity
- T = Current token count
- R = Refill rate per second
- Δt = Elapsed time in milliseconds

The refill operation is:

    T = min(B, T + R * Δt / 1000)

A request is accepted when:

    T >= 1

After acceptance:

    T = T - 1

### Characteristics

Advantages:

- Supports controlled traffic bursts.
- Provides efficient request evaluation.
- Allows configurable average request rates.
- Requires very little memory.

Disadvantages:

- Permits bursts up to bucket capacity.
- Does not guarantee uniform request spacing.
- Requires accurate time measurement.

### Typical Applications

- REST APIs.
- Authentication endpoints.
- Public developer APIs.
- Cloud service endpoints.
- Distributed request gateways.

## 5. Algorithm 2: Leaky Bucket

### Working Principle

The leaky bucket algorithm represents incoming requests
as items entering a limited-capacity queue.

The queue drains continuously at a configured rate.

New requests are accepted when sufficient queue capacity exists.

When a request arrives:

1. Calculate elapsed time.
2. Drain the queue according to the leakage rate.
3. Ensure queue occupancy cannot become negative.
4. Check available queue capacity.
5. Accept the request if capacity exists.
6. Reject the request when the queue is full.

This implementation models queue occupancy as a continuous
quantity. It does not simulate actual worker execution.

### Mathematical Model

Let:

- B = Maximum queue capacity
- Q = Current queue occupancy
- R = Leakage rate per second
- Δt = Elapsed time in milliseconds

Queue drainage:

    Q = max(0, Q - R * Δt / 1000)

A request is accepted when:

    Q + 1 <= B

After acceptance:

    Q = Q + 1

### Characteristics

Advantages:

- Controls traffic bursts.
- Models a bounded request queue.
- Provides a predictable drainage rate.
- Helps protect downstream processing systems.

Disadvantages:

- Requests can be rejected when the queue is full.
- Queueing can introduce waiting time.
- Does not inherently provide priority scheduling.

### Typical Applications

- Network traffic shaping.
- Message processing.
- Background job systems.
- Task queues.
- Controlled downstream service access.

## 6. Algorithm 3: Sliding Window

### Working Principle

The sliding-window algorithm tracks accepted request timestamps.

For each incoming request, it examines the configured
time interval immediately preceding the current timestamp.

Expired requests are removed.

The incoming request is accepted only when the number
of remaining requests is below the configured capacity.

### Mathematical Model

Let:

- B = Maximum requests permitted.
- W = Window duration.
- t = Current timestamp.
- S = Previously accepted request timestamps.

The active interval is:

    (t - W, t]

Remove timestamps satisfying:

    timestamp <= t - W

Calculate the active request count:

    N = number of remaining timestamps

Accept when:

    N < B

After acceptance, append the current timestamp.

### Characteristics

Advantages:

- Enforces a precise rolling request limit.
- Prevents fixed-window boundary bursts.
- Provides predictable request counting.
- Supports strict API quotas.

Disadvantages:

- Requires timestamp storage.
- Memory consumption increases with request volume.
- Requires cleanup of expired entries.

### Typical Applications

- API request quotas.
- Login attempt restrictions.
- Public service endpoints.
- Per-user request limits.
- Abuse prevention.

## 7. Architecture

The project follows a common logical processing architecture.

Incoming Request
    |
    v
Input Validation
    |
    v
Algorithm Selection
    |
    +---- Token Bucket
    |
    +---- Leaky Bucket
    |
    +---- Sliding Window
    |
    v
State Evaluation
    |
    v
Request Decision
    |
    +---- ALLOW
    |
    +---- DENY

Each implementation maintains its own limiter state.

The PostgreSQL implementation additionally maintains
persistent state for named limiters.

## 8. Implementation Details

### Python

Features:

- Object-oriented implementation.
- Decimal arithmetic for token and queue calculations.
- deque for efficient sliding-window operations.
- argparse-based configuration.
- Input validation.
- Exception handling.

Execution:

    python rate_limiter.py token 10 5000 2

    python rate_limiter.py leaky 10 5000 2

    python rate_limiter.py sliding 10 5000 2

### JavaScript

Requirements:

- Node.js.

Features:

- ES6 classes.
- Async readline input processing.
- Safe integer validation.
- Efficient timestamp queue management.
- Periodic array compaction.
- Exception handling.

Execution:

    node rate_limiter.js token 10 5000 2

    node rate_limiter.js leaky 10 5000 2

    node rate_limiter.js sliding 10 5000 2

### C++17

Requirements:

- C++17-compatible compiler.

Features:

- Strongly typed algorithm selection.
- Encapsulated limiter state.
- long double arithmetic.
- STL queue.
- Input validation.
- Exception handling.

Compilation:

    g++ -std=c++17 -O2 -Wall -Wextra -pedantic rate_limiter.cpp -o rate_limiter

Execution:

    ./rate_limiter token 10 5000 2

    ./rate_limiter leaky 10 5000 2

    ./rate_limiter sliding 10 5000 2

### Java 17

Requirements:

- Java Development Kit 17.

Features:

- Enum-based algorithm selection.
- Object-oriented state management.
- BigDecimal arithmetic.
- ArrayDeque for timestamp storage.
- BufferedReader input processing.
- Input validation and exception handling.

Compilation:

    javac RateLimiter.java

Execution:

    java RateLimiter token 10 5000 2

    java RateLimiter leaky 10 5000 2

    java RateLimiter sliding 10 5000 2

### PostgreSQL

Requirements:

- PostgreSQL 14 or newer.

Features:

- Dedicated rate_limiting schema.
- Persistent limiter state.
- PL/pgSQL request evaluation.
- Database-level input validation.
- Transaction-level advisory locking.
- Row-level locking.
- Independent named limiters.
- Configuration consistency checks.

Execute the SQL script using:

    psql -U postgres -d your_database -f rate_limiter.sql

Example:

    SELECT rate_limiting.check_request(
        'customer-api',
        'token',
        10,
        5000,
        2,
        1000
    );

The function returns:

    TRUE

or:

    FALSE

TRUE indicates an accepted request.

FALSE indicates a rejected request.

The limiter configuration is associated with its name.
Use a new name or explicitly reset the existing state when
changing an algorithm or its configuration.

## 9. Input Format

All four application implementations accept timestamps
through standard input.

Example:

    0
    100
    200
    300
    400
    500
    1000
    1500
    2000
    3000

Example execution:

    python rate_limiter.py token 3 5000 1

Expected output:

    Timestamp(ms),Decision
    0,ALLOW
    100,ALLOW
    200,ALLOW
    300,DENY
    400,DENY
    500,DENY
    1000,ALLOW
    1500,ALLOW
    2000,ALLOW
    3000,DENY

The sliding-window algorithm uses the configured window duration.
The token and leaky bucket algorithms use the configured rate.

## 10. Validation and Security

The implementations enforce the following checks:

1. Algorithm must be supported.
2. Capacity must be positive.
3. Window duration must be positive.
4. Rate must be finite and positive.
5. Timestamps must be non-negative.
6. Timestamps must be non-decreasing.
7. Invalid input must produce an error.
8. Rejected requests must not consume additional tokens.
9. Rejected requests must not increase queue occupancy.
10. Expired sliding-window requests must be removed.

### PostgreSQL Security Considerations

The PostgreSQL implementation uses:

- Parameterized function arguments.
- Database-managed transactions.
- Advisory transaction locks.
- Row-level state protection.
- Configuration consistency validation.

The application database role should receive only the
permissions required to execute the function and access
the intended schema.

For production, consider exposing a controlled database
function through an application service instead of
granting unrestricted table access.

A hash-based advisory lock can theoretically experience
hash collisions. Such collisions may serialize unrelated
limiters but do not bypass their state checks.

## 11. Complexity Analysis

Let:

- N = Number of incoming requests.
- K = Number of active requests in a sliding window.
- B = Bucket capacity.

| Algorithm | Request Time | State Memory |
|---|---|---|
| Token Bucket | O(1) | O(1) |
| Leaky Bucket | O(1) | O(1) |
| Sliding Window | O(1) amortized | O(K) |

### Token Bucket

Each request performs a constant number of arithmetic
operations.

Time complexity:

    O(1)

Space complexity:

    O(1)

### Leaky Bucket

Each request updates queue occupancy using elapsed time.

Time complexity:

    O(1)

Space complexity:

    O(1)

### Sliding Window

Each accepted timestamp is inserted once and removed once.

Individual requests can remove multiple expired timestamps.

Across N requests, each timestamp is inserted and removed
at most once.

Amortized time complexity:

    O(1)

Space complexity:

    O(K)

The PostgreSQL sliding-window implementation uses array
filtering and rebuilding, giving O(K) processing time per
request and O(K) storage.

## 12. Performance Considerations

### Token Bucket

Recommended when:

- Short traffic bursts are acceptable.
- Average request rates must be controlled.
- Low memory consumption is important.

### Leaky Bucket

Recommended when:

- Downstream traffic should be smoothed.
- Queue capacity must remain bounded.
- Predictable processing rates are important.

### Sliding Window

Recommended when:

- Exact rolling request quotas are required.
- Burst behavior across window boundaries matters.
- Request-level tracking is acceptable.

### Production Optimization

For high-throughput deployments:

- Use monotonic clocks for measuring elapsed durations.
- Avoid floating-point precision problems in critical quota
  calculations.
- Use atomic state updates.
- Partition limiter state by customer or API key.
- Use bounded state storage and expiration policies.
- Monitor rejection rates.
- Protect limiter state against unbounded client identifiers.
- Consider Redis or another shared state store.
- Apply distributed locking or atomic server-side operations
  when multiple application instances share a limiter.
- Use a trusted server-side identity instead of client-supplied
  identifiers.

The command-line implementations process requests sequentially.
The PostgreSQL implementation serializes updates for each
named limiter.

The SQL function should be called within a transaction.
Its advisory lock is held until the transaction completes.
Keep transactions short to avoid unnecessary contention.

## 13. Edge Cases

The implementations address:

- First incoming request.
- Empty input.
- Invalid algorithm names.
- Zero capacity.
- Negative timestamps.
- Non-monotonic timestamps.
- Empty sliding windows.
- Full token buckets.
- Empty token buckets.
- Full leaky buckets.
- Queue drainage to zero.
- Multiple requests at the same timestamp.
- Long periods without incoming traffic.
- Expiration at the exact sliding-window boundary.
- Invalid numeric configuration.

For the sliding window, a request exactly W milliseconds
older than the current request is expired.

## 14. Important Technical Distinctions

| Feature | Token Bucket | Leaky Bucket | Sliding Window |
|---|---|---|---|
| Main mechanism | Token replenishment | Queue drainage | Timestamp tracking |
| Allows bursts | Yes | Limited by queue capacity | Limited by rolling quota |
| State | Token count | Queue occupancy | Request timestamps |
| Memory | Constant | Constant | Proportional to active requests |
| Smooths traffic | No | Yes, when paired with a service queue | No |
| Exact rolling quota | No | No | Yes |
| Main purpose | Rate control | Traffic shaping | Request quotas |

The leaky-bucket implementation in this project models
queue occupancy rather than actual request execution.
A production worker queue would need a separate processing
component to execute queued requests at the configured rate.

## 15. Testing Strategy

Recommended tests include:

1. Verify that the first request is accepted.
2. Verify that requests exceeding capacity are rejected.
3. Verify token replenishment after elapsed time.
4. Verify token capacity is never exceeded.
5. Verify leaky-bucket drainage.
6. Verify that full queues reject new requests.
7. Verify sliding-window expiration.
8. Verify exact window-boundary behavior.
9. Verify simultaneous timestamps.
10. Verify invalid input rejection.
11. Verify independent limiter instances.
12. Verify PostgreSQL concurrent request handling.
13. Verify configuration mismatch rejection.
14. Verify state persistence between database calls.

For consistent comparison, use the same timestamps and
configuration parameters across all implementations.

## 16. Limitations

These implementations are educational, executable reference
implementations.

They do not provide:

- HTTP server integration.
- Authentication.
- Client identity management.
- Distributed synchronization across application processes.
- Automatic retry handling.
- HTTP 429 response generation.
- Retry-After header generation.
- Persistent state for the Python, JavaScript, C++17,
  and Java 17 implementations.

The PostgreSQL implementation provides persistent state
for named limiters, subject to transaction commits.

For a production API gateway, combine the rate limiter
with authentication, observability, distributed state
management, and appropriate request rejection responses.

## 17. Learning Outcomes

After completing this project, developers should understand:

- Rate-limiting fundamentals.
- Traffic shaping.
- Token replenishment.
- Queue-based throttling.
- Rolling request windows.
- Time-dependent state management.
- Amortized algorithm complexity.
- Database concurrency control.
- Transaction isolation considerations.
- Cross-language algorithm implementation.
- API resource protection.
- Distributed rate-limiting architecture.

## 18. Project Summary

This project provides five independent implementations
of three fundamental rate-limiting algorithms.

The Python, JavaScript, C++17, and Java 17 implementations
demonstrate in-memory request evaluation.

The PostgreSQL implementation demonstrates persistent
state management and transaction-safe updates.

Together, these implementations provide a practical
foundation for API gateways, backend services, cloud
platforms, and distributed application infrastructure.
