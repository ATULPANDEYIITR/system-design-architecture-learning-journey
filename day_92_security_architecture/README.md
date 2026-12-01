# Security Architecture: Authentication, Sessions, Tokens, OAuth 2.0 and JWT

## 1. Architecture and Security Boundaries

Authentication architecture establishes how an application identifies users, verifies credentials, maintains authenticated state and authorizes access to protected resources.

The implementation separates identity verification, credential management, session management, token management, delegated authorization and access control.

These mechanisms solve different security problems.

| Component | Primary responsibility |
|---|---|
| Authentication | Establish the identity of a user or service |
| Authorization | Determine which operations an authenticated identity may perform |
| Session management | Maintain authenticated state across requests |
| Access tokens | Represent authorization for protected resources |
| Refresh tokens | Obtain replacement access credentials |
| OAuth 2.0 | Delegate authorization between applications |
| PKCE | Protect authorization-code exchanges |
| JWT | Represent claims in a signed token format |
| RBAC | Assign permissions through organizational roles |
| Audit logging | Record security-relevant events |

### Architectural workflow

Identity registration
→ Credential storage
→ Authentication
→ Session or token issuance
→ Credential validation
→ Authorization policy evaluation
→ Protected resource access
→ Expiration, revocation or renewal
→ Security audit

Authentication and authorization must remain separate. A valid identity does not automatically imply permission to access every application resource.

## 2. Identity and Password Authentication

### Identity management

An identity represents a user or service within an application.

The implementations maintain the following information:

- Unique user identifier.
- Username.
- Password credential metadata.
- Account status.
- Assigned roles.
- Failed authentication attempts.
- Account creation and activity information.

The account lifecycle distinguishes three states:

| State | Meaning |
|---|---|
| Active | Authentication and authorization are permitted |
| Locked | Authentication is temporarily or administratively restricted |
| Disabled | The identity is unavailable for normal access |

Account status must be checked independently of password validity.

### Password hashing

Passwords must never be stored as plaintext or encrypted using a reversible application key.

The implementations use PBKDF2-HMAC-SHA256 for password derivation in Python and JavaScript, and PBKDF2-HMAC-SHA256 in Java.

The database supports password-hash metadata for Argon2id, bcrypt and PBKDF2-SHA256.

A password hashing process uses:

- A randomly generated salt.
- A computationally expensive derivation function.
- A configured work factor.
- A stored derived hash.
- Constant-time comparison where supported.

The verification process is:

1. Retrieve the account's credential metadata.
2. Obtain the supplied password.
3. Derive a candidate hash using the stored salt and parameters.
4. Compare the candidate with the stored hash.
5. Update authentication state.
6. Record the security event.

The work factor must be calibrated against the application's performance requirements and updated as hardware capabilities change.

### Account lockout

Repeated authentication failures can indicate password guessing or credential stuffing.

The implementations maintain failed-attempt counters and lock accounts after five unsuccessful attempts.

Account lockout should be combined with rate limiting, IP-based monitoring, anomaly detection and recovery controls.

A permanent lockout policy without a recovery mechanism can create an availability problem or enable denial-of-service attacks against legitimate users.

## 3. Session Management

A session maintains authenticated application state after successful authentication.

A session identifier is a reference to server-side authentication state. It is not itself a password or a complete representation of user permissions.

### Session lifecycle

Creation
→ Identifier issuance
→ Client stores session identifier
→ Client sends identifier with requests
→ Server validates session
→ Authorization evaluation
→ Renewal or expiration
→ Revocation

### Server-side sessions

The Python, JavaScript, C++ and Java implementations maintain session records containing:

| Attribute | Purpose |
|---|---|
| Session ID | Identifies a session |
| User ID | Identifies the associated account |
| Creation time | Records session establishment |
| Expiration time | Defines the maximum lifetime |
| CSRF token | Supports request-origin protection |
| Status | Indicates whether the session remains usable |

The PostgreSQL implementation stores a digest of the session identifier rather than the original bearer credential.

This reduces the impact of a database disclosure because an attacker cannot directly reuse a stored digest as the original session credential.

### Session expiration

Two important session time limits are:

- Idle timeout: expires a session after a period without activity.
- Absolute timeout: expires a session after a maximum total lifetime.

The implementations demonstrate expiration using absolute lifetimes. A production system should enforce idle expiration separately.

### Session revocation

Revocation invalidates an existing session before its normal expiration.

Typical reasons include:

- Logout.
- Password compromise.
- Account disablement.
- Administrative intervention.
- Suspicious activity.
- Account lockout.

A distributed deployment must ensure that session revocation propagates across application instances.

### Session security controls

Production session cookies should normally use:

- `Secure`, restricting transmission to HTTPS.
- `HttpOnly`, preventing ordinary JavaScript access.
- `SameSite`, limiting cross-site cookie transmission.
- Appropriate cookie expiration.
- Session identifier rotation after authentication and privilege changes.

Session identifiers must be unpredictable and protected against fixation and theft.

## 4. CSRF Protection

Cross-Site Request Forgery occurs when an attacker causes a browser to submit an authenticated request to another application.

The browser may automatically attach authentication cookies to the request.

A CSRF token provides an additional validation mechanism for state-changing requests.

The Python, JavaScript and Java implementations associate a CSRF token with each session.

The server validates the supplied token against the session's expected value.

The PostgreSQL implementation stores a digest of the CSRF token.

CSRF protection should be combined with appropriate `SameSite` cookie settings and Origin or Referer validation where applicable.

CSRF tokens do not prevent XSS. An attacker capable of executing malicious JavaScript within the application's origin may be able to perform authenticated actions.

## 5. Access Tokens and Refresh Tokens

Tokens are credentials that represent an authorization context or authenticate a request.

An opaque token and a JWT have different internal structures and validation requirements.

### Opaque access tokens

An opaque token contains no directly interpretable application claims.

The resource server validates the token by consulting an authoritative token store or introspection service.

The database stores a SHA-256 digest of the issued token.

The token is presented by the client, hashed by the server and matched against the stored digest.

Advantages:

- Centralized revocation.
- Server-controlled expiration.
- Limited information exposure.
- Straightforward token lifecycle management.

Tradeoffs:

- Requires a database or introspection lookup.
- Adds storage and network overhead.
- Distributed deployments need reliable token-store availability.

### Access tokens

Access tokens are used to access protected resources.

The demonstration uses a 15-minute lifetime.

A production access token should have a limited scope, audience and lifetime appropriate to its purpose.

Access tokens should not be used as long-term credentials.

### Refresh tokens

Refresh tokens are used to obtain replacement access tokens.

They generally have a longer lifetime and should be protected more carefully.

The demonstration uses a seven-day refresh-token lifetime.

Refresh tokens should be stored in a protected client-side location and never exposed to unrelated resource servers.

### Refresh-token rotation

Rotation replaces an existing refresh token with a new refresh token.

The workflow is:

1. Client submits a refresh token.
2. Server validates its identity, expiration and account status.
3. Server invalidates the original token.
4. Server issues a replacement access token.
5. Server issues a replacement refresh token.
6. Server records the relationship between credentials.

### Refresh-token replay detection

If an already rotated refresh token is presented again, the server treats the event as a possible credential compromise.

The demonstration marks the entire token family as compromised and invalidates its associated tokens.

This behavior prevents an attacker from continuing to use previously issued credentials from the same family.

In a distributed production system, rotation must be atomic. Database transactions, row-level locking and unique token identifiers help prevent concurrent refresh requests from successfully reusing the same credential.

## 6. JSON Web Tokens

JWT is a compact token format for representing claims between parties.

A JWT commonly contains three Base64URL-encoded components:

Header
→ Payload
→ Signature

The components are separated by periods.

### JWT header

The header identifies the token type and signing algorithm.

The implementations use:

| Header attribute | Value |
|---|---|
| `typ` | JWT |
| `alg` | HS256 |

### JWT payload

The payload contains claims.

The demonstration implements:

| Claim | Meaning |
|---|---|
| `sub` | Subject identifier |
| `iss` | Token issuer |
| `aud` | Intended audience |
| `iat` | Issued-at timestamp |
| `exp` | Expiration timestamp |
| `jti` | Unique token identifier |
| `roles` | Application role information |

Claims should contain only information necessary for the intended authorization process.

JWT payloads are encoded, not encrypted. Anyone possessing the token can ordinarily decode its header and payload.

Sensitive personal information, passwords and secret keys must not be placed in an ordinary signed JWT.

### HS256 signing

HS256 uses HMAC with SHA-256.

The signature is calculated over the encoded header and payload.

Conceptually:

`signature = HMAC-SHA256(secret, encoded_header + "." + encoded_payload)`

Verification requires recalculating the signature and comparing it with the received signature.

The implementations enforce an explicit HS256 algorithm check.

They also validate issuer, audience, expiration and token identifiers.

### JWT expiration and revocation

JWTs are commonly used without a database lookup for every request.

This provides efficient stateless verification but makes immediate revocation more difficult.

The Python, JavaScript and Java demonstrations maintain revoked JWT identifiers.

The PostgreSQL implementation maintains a JWT registry with revocation timestamps.

A production deployment must choose an explicit revocation strategy:

- Short-lived access tokens.
- Revocation lists.
- Token introspection.
- Session-version checks.
- Key rotation.
- Centralized authorization state.

The choice depends on the application's security and availability requirements.

### Signed JWT versus encrypted JWT

A signed JWT provides integrity and authenticity when correctly verified.

It does not provide confidentiality.

An encrypted JWT uses JSON Web Encryption (JWE) and provides a different security property.

Signing and encryption should not be treated as interchangeable.

## 7. OAuth 2.0 and PKCE

OAuth 2.0 is an authorization framework that allows a client application to obtain delegated access to protected resources.

OAuth 2.0 is not, by itself, a user-authentication protocol.

OpenID Connect adds an identity layer on top of OAuth 2.0.

### Authorization Code flow

The general authorization-code workflow is:

Client application
→ Authorization server
→ User authentication and consent
→ Authorization code
→ Client callback
→ Token endpoint
→ Access token

The authorization code is an intermediate credential.

It should be short-lived and single-use.

### OAuth state

The `state` parameter connects an authorization request with its corresponding callback.

It helps prevent authorization-response CSRF.

The application generates a cryptographically unpredictable state value and validates it when processing the callback.

The Python, JavaScript and Java implementations store OAuth transactions and reject reused or expired states.

The PostgreSQL implementation stores a digest of the state value.

### PKCE

Proof Key for Code Exchange adds a verifier-based protection mechanism to the authorization-code flow.

It is particularly important for public clients.

PKCE uses two values:

- `code_verifier`: a high-entropy secret generated by the client.
- `code_challenge`: a derived value sent in the authorization request.

With the S256 method:

`code_challenge = BASE64URL(SHA256(code_verifier))`

The token endpoint verifies that the submitted verifier produces the original challenge.

This helps prevent an intercepted authorization code from being exchanged by an unauthorized party.

### OAuth redirect URI validation

Redirect URIs must be registered and validated.

The implementations demonstrate exact redirect URI matching.

Loose matching or unrestricted redirects can enable authorization-code theft and token leakage.

### OAuth implementation boundary

The source implementations simulate OAuth transaction validation and PKCE.

They do not implement a complete interoperable OAuth authorization server.

A complete deployment also requires authorization endpoints, consent handling, authorization-code issuance, token endpoints, client authentication where applicable, scope enforcement and secure token delivery.

For user authentication through an external identity provider, OpenID Connect validation must also verify the ID token and its required claims.

## 8. Role-Based Access Control

Authentication establishes identity. Authorization evaluates whether an identity may perform a requested operation.

Role-Based Access Control assigns permissions through roles.

Example:

| User | Role | Permission |
|---|---|---|
| Security administrator | Admin | Manage security |
| Developer | Developer | Read and write API data |
| Finance employee | Finance | Read financial reports |
| Standard user | User | Read permitted application data |

### RBAC evaluation

The authorization process evaluates:

1. Whether the identity is authenticated.
2. Whether the account remains active.
3. Whether the requested resource exists.
4. Whether the user has an appropriate role.
5. Whether that role grants the required permission.

The C++ and Java implementations use explicit policy evaluation.

The PostgreSQL implementation represents users, roles, permissions and their relationships using relational tables.

### Least privilege

Users should receive only the permissions required for their responsibilities.

Administrative permissions should be separated from ordinary application access.

Role assignments should be reviewed periodically, particularly when organizational responsibilities change.

For more complex systems, RBAC can be supplemented with Attribute-Based Access Control, resource ownership checks and contextual authorization policies.

## 9. Python Implementation

The Python implementation is a self-contained authentication workflow simulator.

### Main components

| Component | Responsibility |
|---|---|
| `PasswordManager` | Password derivation and verification |
| `JWTManager` | JWT creation and verification |
| `AuthenticationService` | Identity and authentication lifecycle |
| `Session` | Server-side session state |
| `TokenRecord` | Opaque token metadata |
| `OAuthTransaction` | OAuth state and PKCE transaction |
| `SecurityTests` | Security behavior verification |

The implementation uses dataclasses, enums, dictionaries, sets, exceptions and standard-library cryptographic primitives.

### Important behavior

- Duplicate account registration is rejected.
- Incorrect passwords increase failure counters.
- Excessive failures lock an account.
- Sessions support expiration and revocation.
- CSRF validation is enforced when requested.
- JWT signatures and claims are checked.
- Refresh tokens are rotated.
- Reused refresh tokens are rejected.
- OAuth state is consumed after successful validation.
- RBAC decisions are evaluated separately from authentication.

The tests exercise successful and unsuccessful authentication paths.

The in-memory dictionaries are suitable for learning and simulation, not multi-process production storage.

## 10. JavaScript Implementation

The JavaScript implementation adopts an asynchronous, event-driven architecture.

### Main components

| Component | Responsibility |
|---|---|
| `PasswordHasher` | Asynchronous PBKDF2 |
| `JWTService` | JWT signing and verification |
| `SessionManager` | Session lifecycle |
| `TokenManager` | Opaque tokens and rotation |
| `OAuthPKCE` | Authorization transaction validation |
| `AccountService` | Account operations and security events |

`EventEmitter` publishes authentication events without requiring every consumer to be embedded in the account service.

Events include:

- `account.registered`
- `authentication.succeeded`
- `authentication.failed`

This separation supports monitoring, alerting and audit integrations.

JavaScript `Map` structures maintain account, session and token state.

Asynchronous PBKDF2 avoids blocking the main event loop during password derivation.

The refresh-token manager invalidates an entire token family following replay detection.

The implementation is suitable for Node.js 18 or later.

## 11. C++17 Implementation

The C++ implementation focuses on a repository-independent security decision engine suitable for an enterprise service boundary.

### Main components

| Component | Responsibility |
|---|---|
| `Account` | Identity and account status |
| `Session` | Authenticated session |
| `Token` | Access and refresh credential state |
| `ResourcePolicy` | Resource-level authorization rules |
| `AuthorizationEngine` | Authentication and policy enforcement |

The program uses:

- Structures for domain data.
- Enumerations for security states.
- `unordered_map` for indexed state retrieval.
- `set` for role and token-family tracking.
- `optional` for optional session input.
- Exceptions for failed security operations.
- STL algorithms for account and permission evaluation.

The authorization engine distinguishes an unauthenticated request from a request made by an authenticated user without the required role.

Refresh-token rotation demonstrates token-family compromise handling.

The implementation uses generated identifiers and simulated credential fingerprints.

It does not implement cryptographically secure password hashing, JWT signing or token fingerprinting. Its credential verification is a domain-model demonstration rather than a production authentication implementation.

## 12. Java 17 Implementation

The Java implementation models authentication as an enterprise service architecture.

### Main components

| Component | Responsibility |
|---|---|
| `AccountService` | Identity registration and authentication |
| `PasswordService` | PBKDF2 password operations |
| `SessionService` | Session state and revocation |
| `JWTService` | Signed JWT lifecycle |
| `TokenService` | Opaque token lifecycle |
| `OAuthService` | PKCE transaction handling |
| `AuthorizationPolicy` | RBAC evaluation |
| `AuditService` | Security event recording |

Java records represent immutable domain data.

Concurrent collections support shared in-memory service state.

The token rotation operation uses synchronization to demonstrate atomic lifecycle changes within one application instance.

The OAuth service uses atomic state consumption to reject repeated callback processing.

The authorization policy separates resource permission evaluation from identity authentication.

The Java implementation uses standard JDK cryptographic services, including PBKDF2-HMAC-SHA256 and HmacSHA256.

The simplified JWT claim extraction is intended for controlled demonstration tokens. Production JWT processing should use a mature JWT library with strict parsing, algorithm restrictions and complete standards-compliant validation.

## 13. PostgreSQL Implementation

The PostgreSQL script models a relational security architecture.

### Database relationships

Users
→ Password Credentials

Users
→ User Roles
→ Roles
→ Role Permissions
→ Permissions

Users
→ Sessions

Users
→ Token Families
→ Tokens

Users
→ JWT Registry

OAuth Clients
→ Redirect URIs

OAuth Clients
→ OAuth Transactions
→ Authorization Codes

Users
→ Authentication Audit

### Important tables

| Table | Function |
|---|---|
| `users` | Identity and account state |
| `password_credentials` | Password hash metadata |
| `roles` | Organizational roles |
| `permissions` | Application permissions |
| `user_roles` | User-role assignments |
| `role_permissions` | Role-permission assignments |
| `sessions` | Server-side session state |
| `token_families` | Token rotation and compromise tracking |
| `tokens` | Opaque token metadata |
| `jwt_registry` | JWT issuance and revocation records |
| `oauth_clients` | Registered OAuth clients |
| `oauth_redirect_uris` | Permitted callback addresses |
| `oauth_transactions` | State and PKCE transaction metadata |
| `oauth_authorization_codes` | Authorization-code metadata |
| `authentication_audit` | Security event history |
| `security_policies` | Configurable security limits |

### Database integrity

Primary keys uniquely identify records.

Foreign keys maintain relationships between identities, roles, permissions, sessions and tokens.

Check constraints validate expiration times, account counters and supported credential algorithms.

Indexes support:

- User session lookup.
- Active token retrieval.
- Token-family investigations.
- JWT revocation lookup.
- Audit event retrieval.
- OAuth expiration processing.

Partial indexes reduce the amount of irrelevant data scanned for active sessions and unrevoked JWT records.

### Transaction management

The refresh-token procedure uses row-level locking to prevent multiple concurrent requests from successfully rotating the same credential.

The procedure also detects reuse and compromises the token family.

The session creation and account revocation workflows use database transactions to preserve consistency.

A database transaction cannot independently guarantee that a complete distributed authentication operation is atomic across an application server, browser and external identity provider. Application-level coordination is still necessary.

## 14. Security Failure Scenarios

| Failure scenario | Expected control |
|---|---|
| Incorrect password | Reject authentication and record failure |
| Excessive failed logins | Lock account and revoke active sessions |
| Expired session | Reject session |
| Revoked session | Reject session |
| CSRF mismatch | Reject state-changing request |
| Modified JWT payload | Reject signature |
| Unsupported JWT algorithm | Reject token |
| Expired JWT | Reject token |
| Revoked JWT | Reject token identifier |
| Invalid refresh token | Reject refresh operation |
| Refresh-token replay | Compromise token family |
| Invalid OAuth state | Reject callback |
| Expired OAuth transaction | Reject callback |
| Incorrect PKCE verifier | Reject authorization-code exchange |
| Unregistered redirect URI | Reject OAuth request |
| Disabled identity | Reject authentication and authorization |
| Missing application permission | Deny resource access |

## 15. Production Security Considerations

### Transport security

All authentication and token exchange endpoints must use HTTPS.

TLS certificate validation must remain enabled.

Credentials and tokens should never be transmitted through insecure channels.

### Secret management

Signing keys, password-related secrets and application credentials must not be hardcoded in application source files.

Production deployments should use managed secret storage, appropriate key rotation and access restrictions.

### JWT key management

HS256 requires the issuer and verifier to share a secret.

For distributed systems, asymmetric signing can reduce the need to distribute signing secrets to every resource server.

Private signing keys should remain within the authorized signing boundary.

### Token storage

Browser-based applications require careful token-storage decisions.

Long-lived bearer credentials should not be exposed to browser scripts unnecessarily.

HttpOnly secure cookies, appropriately designed backend-for-frontend architectures and short-lived credentials can reduce exposure.

### Distributed state

The in-memory implementations do not provide persistence across process restarts.

A production architecture should use shared storage or an appropriately designed distributed session and token service.

Revocation operations must be consistent across application instances.

### Rate limiting

Authentication endpoints should enforce rate limits using multiple dimensions, such as:

- Account identifier.
- Source IP.
- Device or client identifier.
- Network reputation.
- Authentication failure history.

Rate limiting should not rely exclusively on IP addresses because legitimate users may share network addresses.

### Multi-factor authentication

Passwords alone provide a limited authentication assurance level.

Sensitive enterprise operations should support multi-factor authentication.

Appropriate factors include:

- Passkeys and WebAuthn.
- Hardware security keys.
- Authenticator-based one-time passwords.
- Other organization-approved authentication mechanisms.

The PostgreSQL security policy includes an MFA requirement flag, but complete MFA enrollment and challenge verification are outside the implemented workflows.

### Audit protection

Audit events should be protected against unauthorized modification and deletion.

Production systems should consider centralized logging, restricted database permissions, event correlation, retention policies and alerting.

Credentials, raw access tokens, refresh tokens, passwords and signing secrets must never be included in audit messages.

## 16. Performance and Complexity

| Operation | Main computational cost |
|---|---|
| Account lookup | Average O(1) using hash-based maps |
| Session lookup | Average O(1) using hash-based maps |
| Token lookup | Average O(1) using hash-based maps |
| Role membership | Average O(1) using hash sets |
| Password verification | Depends on configured PBKDF2 work factor |
| JWT signing | O(n) in serialized token size |
| JWT verification | O(n) in serialized token size |
| Token-family revocation | O(t) for t stored tokens |
| SQL permission retrieval | Depends on indexes and relationship cardinality |
| Audit aggregation | Depends on event volume and indexing |

Password hashing is intentionally computationally expensive.

Database indexes improve retrieval but increase storage requirements and write overhead.

Frequent session updates can produce substantial database write traffic. Applications should balance idle-time enforcement, activity recording and database throughput.

JWT verification avoids an obligatory database lookup, but immediate revocation introduces additional state-management costs.

Opaque tokens provide more centralized control but require access to authoritative token state.

## 17. Execution

### Python

Save the first implementation as `authentication.py`.

Run:

`python authentication.py`

The script executes its demonstration and unit tests.

### JavaScript

Save the second implementation as `authentication.js`.

Run:

`node authentication.js`

The script executes asynchronous authentication and security tests.

### C++17

Save the third implementation as `authentication.cpp`.

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic authentication.cpp -o authentication`

Run:

`./authentication`

### Java 17

Save the fourth implementation as `AuthenticationArchitecture.java`.

Compile:

`javac AuthenticationArchitecture.java`

Run:

`java AuthenticationArchitecture`

### PostgreSQL

Save the fifth implementation as `authentication.sql`.

Execute:

`psql -U postgres -d security_database -f authentication.sql`

The executing database role requires permission to create the schema, tables, functions, procedures, triggers, indexes and sample records.

The script uses PostgreSQL's `pgcrypto` extension functionality through `gen_random_uuid()`.

## 18. Implementation Limitations

The five implementations are complementary learning models, not interchangeable production authentication servers.

| Implementation | Main limitation |
|---|---|
| Python | In-memory identity and token storage; simulated OAuth account association |
| JavaScript | In-memory storage; no complete OAuth authorization server |
| C++17 | Simulated credential fingerprints; no production cryptographic verification |
| Java 17 | Simplified JWT parsing; in-memory service state |
| PostgreSQL | Stores credential metadata but does not perform password derivation or JWT signing |

The PostgreSQL schema assumes that cryptographic operations are performed by trusted application services.

The demonstration implementations do not provide complete OpenID Connect, MFA, device management, distributed rate limiting or production key rotation.

These boundaries are important when translating an authentication model into an operational enterprise security architecture.
