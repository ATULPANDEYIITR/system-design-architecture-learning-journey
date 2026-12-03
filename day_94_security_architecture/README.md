# API Security Management System

## 1. System Overview

API security protects application programming interfaces against unauthorized access, excessive requests, malformed input, credential misuse, and abuse of exposed application functionality.

This project implements an API security management system across Python, JavaScript, C++17, Java 17, and PostgreSQL.

The implementations address three principal security controls:

1. API key authentication.
2. Rate limiting.
3. Request validation.

Supporting mechanisms include credential lifecycle management, scope-based authorization, security auditing, endpoint policies, and failure handling.

## 2. API Security Architecture

The system separates authentication, authorization, request validation, and traffic control.

| Component | Responsibility |
|---|---|
| API consumer | Application or service accessing an API |
| API credential | Secret used to establish client identity |
| Credential registry | Stores credential fingerprints and lifecycle information |
| Authentication | Determines whether credentials are valid |
| Authorization | Determines whether an authenticated identity can access an operation |
| Scope | Defines a specific permission |
| Rate limiter | Controls request frequency |
| Request validator | Checks request structure and values |
| Audit service | Records security decisions |
| Security policy | Defines access restrictions |

### Request processing workflow

Client application
→ API gateway or HTTP server
→ Credential authentication
→ Scope authorization
→ Rate-limit evaluation
→ Request validation
→ Business operation
→ Audit logging
→ HTTP response

Each stage has a distinct responsibility.

A request that fails authentication must not proceed to authorization. A request that exceeds its rate limit must not reach the business operation.

## 3. API Key Authentication

### 3.1 API keys

An API key is a credential assigned to an application, integration, or service.

A client sends its credential through an HTTP request header:

`X-API-Key: ak_example_credential`

The server validates the credential before allowing access to protected functionality.

API keys are suitable for identifying service clients, but they do not independently establish the identity of a human user.

### 3.2 Secure credential storage

The implementations use cryptographic fingerprints rather than retaining raw API keys in the credential registry.

The Python, JavaScript, and Java implementations calculate SHA-256 fingerprints.

The C++ implementation deliberately uses a dependency-free demonstration fingerprint. It is not cryptographically secure and must be replaced by a vetted SHA-256 implementation before production use.

A secure credential lifecycle follows this sequence:

- Generate a high-entropy random credential.
- Return the raw credential once.
- Calculate its cryptographic fingerprint.
- Store the fingerprint.
- Authenticate incoming credentials by comparing fingerprints.
- Revoke compromised or unnecessary credentials.
- Issue replacement credentials when rotation is required.

### 3.3 Credential lifecycle

| State | Meaning |
|---|---|
| ACTIVE | Credential can be authenticated |
| REVOKED | Credential has been administratively disabled |
| EXPIRED | Credential has exceeded its validity period |

Credential expiration and revocation are separate conditions.

Expiration is time-based. Revocation is an administrative or security decision.

### 3.4 Credential rotation

Rotation replaces an existing credential with a new one.

The JavaScript and Java implementations demonstrate rotation operations.

A production rotation process should account for deployment coordination, overlapping credentials, service restarts, and rollback requirements. Immediate revocation is appropriate when a credential is compromised.

## 4. API Authorization and Scopes

Authentication and authorization answer different questions.

- Authentication: Who is making the request?
- Authorization: What is that identity permitted to do?

The system uses scopes to represent permissions.

| Scope | Permission |
|---|---|
| `orders:create` | Create orders |
| `orders:read` | Read orders |
| `orders:update` | Modify orders |
| `reports:read` | Access reports |

An authenticated service without `orders:create` cannot create orders.

The Python implementation checks permissions through the authenticated key record.

The JavaScript implementation uses a set-based scope evaluation.

The C++ implementation evaluates scopes through its governance engine.

The Java implementation separates authorization through an `AccessPolicy` interface and `ScopePolicy` implementation.

PostgreSQL represents permissions through the `api_scopes` and `credential_scopes` tables.

This separation supports least-privilege access: each integration receives only the permissions necessary for its operations.

## 5. Rate Limiting

### 5.1 Purpose

Rate limiting restricts how frequently an API client can submit requests.

It helps protect services against:

- Excessive automated traffic.
- Resource exhaustion.
- Accidental request loops.
- Credential misuse.
- Application-level denial-of-service attempts.

Rate limiting is not a complete denial-of-service defense. Network-level protection and distributed traffic controls may also be necessary.

### 5.2 Token bucket algorithm

Python and C++ implement token bucket rate limiting.

The algorithm maintains:

- Bucket capacity.
- Available tokens.
- Refill rate.
- Last update time.

A request consumes one token.

Tokens are replenished according to elapsed time.

The token calculation is:

\[
T_{\text{new}} =
\min(C,T_{\text{old}}+r\Delta t)
\]

Where:

- \(C\) = maximum bucket capacity.
- \(r\) = token refill rate.
- \(\Delta t\) = elapsed time.
- \(T\) = available tokens.

A request is accepted only when sufficient tokens exist.

Token buckets permit controlled bursts while maintaining a long-term request rate.

### 5.3 Sliding-window algorithm

JavaScript and Java implement sliding-window rate limiting.

The algorithm stores request timestamps and removes timestamps outside the configured interval.

A request is accepted when:

\[
N_{\text{active}} < N_{\text{maximum}}
\]

Where:

- \(N_{\text{active}}\) = requests inside the current window.
- \(N_{\text{maximum}}\) = permitted request count.

The JavaScript implementation uses a timestamp collection indexed by client identity.

The Java implementation uses a synchronized timestamp deque.

### 5.4 Algorithm comparison

| Characteristic | Token bucket | Sliding window |
|---|---|---|
| Burst handling | Controlled bursts | Strict window count |
| Storage | Token state | Request timestamps |
| Time calculation | Refill calculation | Timestamp expiration |
| Memory use | Generally lower | Depends on request volume |
| Suitable application | General traffic shaping | Request quotas |

### 5.5 Distributed rate limiting

The source implementations use in-memory state.

This is suitable for demonstrations and single-process applications.

A horizontally scaled production API requires shared rate-limit state or gateway-level enforcement.

Possible deployment architectures include:

- Centralized API gateway enforcement.
- Shared Redis-based counters.
- Distributed rate-limit services.
- Database-backed quota management for lower-volume workflows.

The PostgreSQL implementation demonstrates database-backed request counting. Its transaction isolation and concurrency behavior must be considered before using it as a strict distributed limiter.

## 6. Request Validation

Request validation determines whether incoming data follows the expected schema and business constraints.

The example order endpoint accepts three fields:

| Field | Type | Validation |
|---|---|---|
| `name` | String | Required, non-empty, maximum 100 characters |
| `email` | String | Required, valid email structure |
| `quantity` | Integer | Between 1 and 1000 |

Unknown fields are rejected.

This reduces ambiguity and prevents clients from submitting unexpected properties.

### 6.1 Structural validation

Structural validation checks:

- JSON object type.
- Required fields.
- Allowed fields.
- Data types.
- Maximum lengths.
- Numeric boundaries.

### 6.2 Semantic validation

Semantic validation checks whether data makes sense in the business context.

For example, an order quantity of 500 may be structurally valid, while an order quantity of zero is invalid.

Additional business rules may check inventory availability, customer status, product eligibility, and transaction limits.

### 6.3 Validation failure handling

Invalid requests should not proceed to business processing.

The implementations distinguish validation failures from authentication and authorization failures.

| Failure | HTTP status |
|---|---:|
| Missing or invalid credentials | 401 |
| Insufficient permissions | 403 |
| Invalid request data | 400 |
| Unsupported media type | 415 |
| Request body too large | 413 |
| Excessive requests | 429 |
| Unknown endpoint | 404 |
| Unexpected internal failure | 500 |

Detailed internal exceptions should not be exposed to API consumers.

## 7. Python Implementation

The Python file models API security as a collection of independent services.

### Main classes

| Class | Responsibility |
|---|---|
| `APIKeyManager` | Credential creation, authentication, and revocation |
| `TokenBucket` | Maintains rate-limit tokens |
| `RateLimiter` | Manages client-specific buckets |
| `RequestValidator` | Validates incoming order data |
| `SecurityAudit` | Records security events |
| `APIService` | Coordinates authentication and business processing |
| `SecureAPIHandler` | Exposes the HTTP endpoint |

### Implementation decisions

The implementation uses:

- Dataclasses for credential and rate-limit state.
- Enumerations for credential status.
- Dictionaries for credential and client lookup.
- Sets for permission management.
- Locks for shared mutable state.
- Standard-library HTTP server functionality.
- Assertions for basic security testing.

The HTTP server limits request-body size and checks the content type.

The API key manager returns raw credentials once and retains fingerprints.

### Limitations

The example uses in-memory credentials and order records. They are lost when the process stops.

The token bucket registry is process-local.

Production deployment requires persistent credential storage, TLS, distributed rate limiting, and stronger operational controls.

## 8. JavaScript Implementation

The JavaScript implementation uses an event-driven architecture.

### Main classes

| Class | Responsibility |
|---|---|
| `KeyCrypto` | Credential generation and fingerprinting |
| `APIKeyRegistry` | Credential lifecycle |
| `SlidingWindowLimiter` | Timestamp-based traffic control |
| `OrderValidator` | Request schema validation |
| `SecurityMonitor` | Security event publication |
| `SecureAPI` | HTTP request processing |

### Event-driven security monitoring

The `SecurityMonitor` class extends Node.js `EventEmitter`.

It publishes events such as:

- `order_created`
- `rate_limit_exceeded`

This separates security-event production from event consumption.

The event mechanism can be extended to support monitoring pipelines, alerting systems, and audit integrations.

### Asynchronous processing

The HTTP request handler uses asynchronous functions and request-stream processing.

The body reader enforces a maximum payload size.

The implementation also configures request and header timeouts.

### Limitations

The implementation stores credentials and orders in memory.

Its sliding-window state is local to one process.

The key-rotation operation is suitable for demonstrating credential lifecycle behavior, but a production implementation should coordinate rotation with durable storage and concurrent requests.

## 9. C++17 Implementation

The C++ implementation focuses on domain modeling and policy evaluation.

### Main components

| Component | Responsibility |
|---|---|
| `APIKeyRegistry` | Stores credential records |
| `TokenBucket` | Maintains rate-limit state |
| `RateLimitManager` | Associates clients with buckets |
| `RequestValidator` | Validates endpoint and request data |
| `AuditService` | Stores security events |
| `APISecurityEngine` | Coordinates access decisions |

### Decision model

The engine returns explicit security decisions:

- `ALLOWED`
- `UNAUTHENTICATED`
- `UNAUTHORIZED`
- `RATE_LIMITED`
- `INVALID_REQUEST`

This makes security outcomes distinguishable from generic Boolean results.

The implementation uses STL containers, enumeration types, structured records, exceptions, and object-oriented state management.

### Complexity considerations

| Operation | Typical complexity |
|---|---|
| Credential lookup | Average O(1) |
| Scope lookup | O(log n) using an ordered set |
| Token consumption | O(1) |
| Request validation | O(n) in input length |
| Audit insertion | Amortized O(1) |

The C++ demonstration uses an explicitly non-cryptographic fingerprint to avoid presenting an insecure homemade hash as secure credential storage.

## 10. Java 17 Implementation

The Java implementation follows an enterprise service architecture.

### Main components

| Component | Responsibility |
|---|---|
| `CredentialService` | Credential lifecycle |
| `CredentialCrypto` | Secure random credential generation and SHA-256 fingerprinting |
| `RateLimiter` | Sliding-window enforcement |
| `RequestValidator` | Data and endpoint validation |
| `AccessPolicy` | Authorization contract |
| `ScopePolicy` | Scope-based authorization |
| `AuditService` | Security-event storage |
| `APIService` | Application-level security orchestration |

### Enterprise design decisions

Java records provide immutable request and response data structures.

Interfaces separate authorization policy from the main API service.

Concurrent collections support credential registry access.

The atomic request counter supports concurrent accepted-request accounting.

The rate limiter uses synchronization to protect timestamp-window updates.

Custom exceptions distinguish authentication and authorization failures.

### Policy separation

The `AccessPolicy` interface allows alternative authorization policies without changing the API processing workflow.

A more extensive enterprise implementation could introduce policies based on:

- Consumer identity.
- Endpoint classification.
- Network origin.
- Time restrictions.
- Organizational roles.
- Resource ownership.

## 11. PostgreSQL Database Design

The PostgreSQL implementation provides persistent relational structures for API security management.

### Main tables

| Table | Purpose |
|---|---|
| `api_consumers` | Registered API clients |
| `api_scopes` | Permission definitions |
| `api_credentials` | Credential fingerprints and lifecycle |
| `credential_scopes` | Credential-to-permission assignments |
| `api_endpoints` | Registered API endpoints |
| `rate_limit_policies` | Request quotas |
| `endpoint_rate_limits` | Endpoint-to-policy assignments |
| `validation_results` | Validation outcomes |
| `api_requests` | Request decisions and response metadata |
| `security_audit` | Security-event history |

### Relational structure

API Consumer
→ API Credentials
→ Credential Scopes
→ API Scopes

API Endpoint
→ Required Scope
→ Rate-Limit Policy

API Request
→ Credential
→ Endpoint
→ Validation Result
→ Security Decision

Security Audit
→ Consumer
→ Credential
→ Event

### Integrity controls

The database uses:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- JSONB columns.
- Enumerated security states.
- Partial indexes.
- Composite indexes.
- GIN indexing for validation metadata.

These controls enforce data integrity independently of application-level validation.

### Database functions

`is_credential_eligible()` checks whether a credential and its consumer are active and whether the credential has expired.

`revoke_api_credential()` changes the credential state and records an audit event.

`expire_api_credentials()` processes expired credentials.

`validate_order_payload()` validates JSONB order data.

`credential_can_access_endpoint()` evaluates credential eligibility and scope authorization.

### Database procedure

`process_api_request()` coordinates:

1. Credential eligibility.
2. Endpoint authorization.
3. Rate-limit evaluation.
4. Request validation.
5. Credential usage updates.
6. Request logging.
7. Security audit recording.

The procedure records rejected requests as well as successful requests.

### Transaction handling

The SQL script demonstrates transactional credential revocation.

The revocation operation and its associated audit record execute within the same transaction.

This maintains consistency between credential status and security history.

### Production considerations

The example database uses demonstration credential fingerprints rather than actual issued API credentials.

A production system must provision real cryptographic fingerprints through a secure credential-management service.

The rate-limit procedure uses database request counts. Concurrent transactions can require stronger serialization or atomic quota mechanisms to prevent simultaneous requests from exceeding a configured limit.

Audit tables may require partitioning as request volume increases.

## 12. Security Controls and Operational Considerations

| Security control | Threat addressed | Implementation |
|---|---|---|
| Random credential generation | Credential predictability | Python, JavaScript, Java |
| Credential fingerprinting | Raw-key database exposure | Python, JavaScript, Java |
| Credential revocation | Compromised credentials | All implementations |
| Credential expiry | Long-lived credential exposure | All implementations |
| Scope authorization | Unauthorized operations | All implementations |
| Rate limiting | Excessive API traffic | All implementations |
| Request validation | Malformed input | All implementations |
| Audit logging | Missing security accountability | All implementations |
| Payload limits | Excessive request bodies | Python, JavaScript |
| HTTP error handling | Uncontrolled application failures | Python, JavaScript, Java |

### Additional production controls

A production API security deployment should also consider:

- HTTPS with properly validated TLS certificates.
- Secure secret provisioning and rotation.
- IP-based and network-level traffic restrictions.
- Distributed rate-limit enforcement.
- Request timeouts.
- Maximum header sizes.
- Structured audit retention.
- Monitoring and alerting.
- Replay protection where required.
- Database least-privilege permissions.
- Backup and recovery procedures.
- Protection against SQL injection.
- Consistent authorization enforcement across application instances.

API keys should never be placed in URLs, browser-visible source code, or application logs.

## 13. Performance and Scalability

The main performance considerations are credential lookup, rate-limit state, request validation, and audit storage.

| Component | Scalability concern | Relevant design decision |
|---|---|---|
| Credential registry | Number of registered clients | Indexed fingerprint lookup |
| Scope evaluation | Number of permissions | Set-based membership |
| Token bucket | Active client count | One state object per client |
| Sliding window | Request frequency | Timestamp pruning |
| Validation | Payload size | Bounded request bodies |
| Audit storage | Historical record volume | Indexed and partitionable tables |

In-memory security state is efficient for a single process but does not automatically provide consistency across multiple instances.

A distributed architecture must coordinate credential revocation and rate-limit decisions across all active API servers.

## 14. Testing Scenarios

The source files include tests for successful and rejected requests.

| Test scenario | Expected result |
|---|---|
| Valid credential | Authentication succeeds |
| Unknown credential | Authentication fails |
| Revoked credential | Authentication fails |
| Expired credential | Authentication fails |
| Missing permission | Authorization fails |
| Valid order payload | Validation succeeds |
| Missing required field | Validation fails |
| Invalid email | Validation fails |
| Quantity below minimum | Validation fails |
| Quantity above maximum | Validation fails |
| Excessive request frequency | Request is limited |
| Credential rotation | Replacement credential works |
| Old credential after rotation | Authentication fails |

## 15. Execution Requirements

| File | Runtime | Dependencies |
|---|---|---|
| Python | Python 3.10+ | Standard library |
| JavaScript | Node.js 20+ | Node.js standard library |
| C++ | C++17 compiler | Standard library |
| Java | Java 17 | JDK standard library |
| PostgreSQL | PostgreSQL 15+ | PostgreSQL server |

The C++ program can be compiled using a C++17-compatible compiler.

The Java application uses the public Java 17 language and library features.

The PostgreSQL script creates its own schema and database objects. It requires a database role with sufficient privileges to create schemas, tables, functions, procedures, and triggers.

## 16. Distinction Between the Three Primary Security Controls

| Dimension | API key authentication | Rate limiting | Request validation |
|---|---|---|---|
| Main question | Who is the client? | How frequently can it access the API? | Is the submitted data valid? |
| Input | Credential | Request identity and timestamps | Request body |
| Main mechanism | Fingerprint verification | Token bucket or sliding window | Schema and business rules |
| Failure response | 401 | 429 | 400 |
| Primary purpose | Identity verification | Traffic control | Input integrity |

These controls are complementary rather than interchangeable.

A valid API key does not establish permission to perform every operation.

An authorized client can still exceed its request quota.

A request that passes authentication and rate limiting can still contain invalid data.

The security architecture therefore evaluates all three controls independently before executing the protected business operation.
