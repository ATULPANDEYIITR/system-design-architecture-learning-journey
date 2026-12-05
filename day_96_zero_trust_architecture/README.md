# Zero Trust Architecture: Identity-Centric Security and Least Privilege

## 1. Architecture and Security Objectives

Zero Trust Architecture (ZTA) is a security approach in which access to an organizational resource is evaluated using explicit identity, device, resource, authentication, and contextual information.

Traditional perimeter-based security often treats a user or device inside a corporate network as relatively trustworthy. Zero Trust removes this implicit trust assumption.

A successful network connection does not automatically establish authorization. Every protected-resource request must satisfy the applicable security requirements.

The architecture follows these principles:

- Verify identity explicitly.
- Apply least-privilege permissions.
- Evaluate device security and compliance.
- Make access decisions using current contextual information.
- Restrict access to specific resources and operations.
- Reassess access when security conditions change.
- Record access decisions for investigation and accountability.

### 1.1 Fundamental security principles

| Principle | Technical meaning | Implementation |
|---|---|---|
| Explicit verification | Authenticate and evaluate every request | Identity and device verification |
| Least privilege | Grant only necessary permissions | Resource-specific policies |
| Assume breach | Do not trust network location alone | Context-aware authorization |
| Continuous evaluation | Reassess changing security conditions | Grant validation and revocation |
| Defense in depth | Combine independent security controls | Identity, device, risk and policy checks |
| Default deny | Unmatched requests are rejected | Policy Decision Point |

Zero Trust is not a single authentication product or network appliance. It is an architectural model that coordinates multiple security mechanisms.

## 2. Zero Trust Architecture Components

The implementations use a logical architecture based on identity verification, policy evaluation, and policy enforcement.

### 2.1 Logical architecture

Identity Provider
        |
        v
Identity Verification
        |
        v
Device Verification
        |
        v
Context and Risk Assessment
        |
        v
Policy Decision Point (PDP)
        |
        v
Policy Enforcement Point (PEP)
        |
        v
Protected Resource

        Audit and Monitoring
                 |
                 v
          Security Operations

### 2.2 Policy Decision Point

The Policy Decision Point evaluates whether a particular request satisfies the security policy.

Its inputs include:

- Authenticated identity
- Assigned roles
- Authentication assurance
- Device compliance
- Device ownership
- Requested resource
- Requested operation
- Department or organizational attributes
- Network and location information
- Risk score
- Applicable access policy

Its output is an explicit decision:

| Decision | Meaning |
|---|---|
| ALLOW | The request satisfies all applicable conditions |
| DENY | One or more mandatory conditions fail |
| STEP_UP | Stronger authentication is required |

A STEP_UP decision does not grant access. The identity must complete the additional authentication requirement before the request can be reconsidered.

### 2.3 Policy Enforcement Point

The Policy Enforcement Point enforces the decision at the resource boundary.

It must prevent access when:

- The identity is unknown or disabled.
- The device is not compliant.
- The policy denies the requested operation.
- The risk threshold is exceeded.
- The access grant has expired.
- The grant has been revoked.
- The request does not match the grant's identity, device, resource, or action.

A policy decision that is not enforced at the resource boundary does not provide effective access control.

## 3. Identity-Centric Security

Identity-centric security treats an authenticated identity as an important security attribute rather than relying exclusively on network location.

### 3.1 Identity lifecycle

An identity has a lifecycle:

Registration → Authentication → Authorization → Monitoring → Suspension or Deactivation

The lifecycle includes:

- Identity registration
- Account activation
- Authentication
- Role assignment
- MFA verification
- Access evaluation
- Security monitoring
- Account suspension
- Account deactivation

The Python implementation uses an `IdentityRegistry` to manage identities. Java separates identity registration and authentication into an `IdentityService`. C++ uses an `IdentityRegistry` with explicit validation and lookup operations.

The PostgreSQL implementation stores identity information in the `identities` table and role assignments in `identity_roles`.

### 3.2 Authentication and authorization

Authentication and authorization solve different security problems.

| Mechanism | Question answered |
|---|---|
| Authentication | Who is requesting access? |
| Authorization | What is the authenticated identity permitted to do? |
| Authentication assurance | How strongly was the identity verified? |
| Device verification | Is the requesting device sufficiently trusted? |
| Risk assessment | Does the current context present unacceptable risk? |

Successful authentication does not automatically authorize access.

### 3.3 Authentication assurance levels

The implementations model three authentication levels.

| Level | Mechanism | Assurance |
|---|---|---|
| Password | Password-based authentication | Basic |
| MFA | Multiple authentication factors | Stronger |
| Phishing-resistant | Phishing-resistant authentication | Higher |

An enterprise policy can require a minimum authentication level.

For example, an employee who successfully authenticates using a password may still be required to complete MFA before accessing confidential resources.

Phishing-resistant authentication should be implemented through an appropriate identity provider and authentication protocol. The examples model the resulting assurance level rather than implementing a complete authentication protocol.

## 4. Least-Privilege Access Control

Least privilege means granting an identity only the permissions necessary to perform an authorized task.

Access should be limited by:

- Identity
- Role
- Resource
- Operation
- Department
- Authentication assurance
- Device state
- Risk threshold
- Session duration

### 4.1 Role-based access control

Role-Based Access Control (RBAC) assigns permissions through organizational roles.

Example:

| Role | Resource | Permission |
|---|---|---|
| Employee | Operations Portal | READ |
| Security Analyst | Security Repository | READ |
| Security Analyst | Security Repository | EXECUTE |
| Administrator | Security Repository | READ |
| Administrator | Security Repository | EXECUTE |

The role alone does not establish access. Device compliance, authentication strength, resource restrictions, and contextual conditions must also be evaluated.

### 4.2 Attribute-based access control

Attribute-Based Access Control (ABAC) evaluates attributes associated with the identity, resource, device, action, and request environment.

Example policy:

ALLOW when:

- Identity status is ACTIVE.
- Identity role is SECURITY_ANALYST.
- Device belongs to the authenticated identity.
- Device is compliant.
- Device is managed.
- Identity department matches resource department.
- Authentication level is at least MFA.
- Risk score does not exceed 40.
- Requested action is READ or EXECUTE.

Otherwise, the system denies the request or requires stronger authentication.

The implementations combine role-based and attribute-based controls rather than relying on either mechanism independently.

## 5. Device Trust and Compliance

Zero Trust evaluates devices separately from identities.

A valid employee account must not automatically make every device trustworthy.

Device attributes include:

| Attribute | Purpose |
|---|---|
| Device identifier | Identifies the registered device |
| Owner identity | Establishes device ownership |
| Managed status | Indicates organizational management |
| Compliance status | Represents security-policy compliance |
| Last verification | Measures verification freshness |
| Revocation status | Identifies prohibited devices |

The examples implement three principal device states:

- COMPLIANT
- NON_COMPLIANT
- REVOKED

UNKNOWN represents a device that has not established an acceptable trust state.

### 5.1 Device verification

A device verification process evaluates:

1. Device registration.
2. Ownership.
3. Compliance.
4. Management status.
5. Verification freshness.
6. Revocation state.

The implementations use a fifteen-minute verification freshness limit.

This is an illustrative policy value, not a universal Zero Trust requirement.

A production endpoint-management integration should obtain compliance information from a trusted device-management system.

### 5.2 Device revocation

Device revocation prevents a compromised or unauthorized device from continuing to access protected resources.

The Python, JavaScript, C++ and Java implementations reject revoked devices.

The PostgreSQL trigger prevents a revoked device from being silently reactivated.

A production recovery process should require a separately authorized device re-enrollment workflow.

## 6. Context-Aware Risk Assessment

Zero Trust authorization can consider contextual information rather than evaluating identity attributes alone.

The implementations use a simple weighted risk model.

Risk score:

`Risk = Base Risk + Network Risk + Location Risk + Travel Risk + Behaviour Risk`

The example weights are:

| Condition | Additional risk |
|---|---:|
| Unknown network | 10 |
| Unknown location | 15 |
| Impossible travel | 30 |
| Suspicious behaviour | 25 |

The final risk score is limited to 100.

An illustrative request with:

- Base risk: 10
- Unknown network: Yes
- Unknown location: Yes
- Impossible travel: No
- Suspicious behaviour: No

Produces:

`10 + 10 + 15 = 35`

If the policy permits a maximum risk score of 40, the request can proceed to the remaining policy checks.

A score of 85 exceeds the threshold and results in denial.

### 6.1 Risk-model limitations

The included risk engine is deterministic and rule-based.

It does not independently establish the authenticity of location, network, or behavioural signals.

A production implementation should consider:

- Trusted telemetry sources
- Identity-provider risk information
- Endpoint detection information
- Network detection information
- Geolocation uncertainty
- False-positive handling
- Risk-score calibration
- Event correlation
- Time-dependent threat intelligence

Risk evaluation should not become a substitute for mandatory security controls.

## 7. Access Policy Evaluation

A policy is a structured collection of conditions governing access to a resource.

The implementations use the following evaluation sequence:

1. Retrieve the identity.
2. Verify that the identity is active.
3. Retrieve the device.
4. Verify ownership and compliance.
5. Retrieve the protected resource.
6. Find the applicable policy.
7. Calculate contextual risk.
8. Verify role eligibility.
9. Verify the requested permission.
10. Check device-management requirements.
11. Check department restrictions.
12. Check authentication assurance.
13. Produce the access decision.
14. Record the decision.
15. Issue a scoped grant when permitted.

The policy evaluation uses a default-deny approach.

An absent policy or permission must not be interpreted as permission.

### 7.1 Policy conflict handling

A security system should not resolve conflicting policies by automatically selecting the most permissive result.

The implementations use one applicable policy per resource.

A production policy-management system may support multiple policy scopes, such as:

- Organizational policies
- Department policies
- Resource policies
- Identity-specific restrictions
- Emergency restrictions

Mandatory deny conditions should take precedence over permissive rules.

Policy versioning and conflict resolution should be explicit.

## 8. Short-Lived Access Grants

A successful access decision can produce a limited-duration access grant.

The grant is restricted to:

- One identity
- One device
- One resource
- One action
- One expiration time

Example:

| Grant attribute | Value |
|---|---|
| Identity | USR-001 |
| Device | DEV-001 |
| Resource | RES-001 |
| Action | READ |
| Duration | 15 minutes |
| Status | ACTIVE |

The grant cannot be reused by another identity, device, resource, or operation.

### 8.1 Grant lifecycle

Policy evaluation
       |
       v
     ALLOW
       |
       v
Grant issuance
       |
       v
Scope validation
       |
       v
Continuous validation
       |
       +------> Expiration
       |
       +------> Revocation

A grant is not a permanent authorization.

The implementation distinguishes initial access authorization from subsequent grant validation.

A production system should also reconsider authorization when important identity, device, resource, or policy conditions change.

## 9. Continuous Access Evaluation

Continuous Access Evaluation means reassessing access when relevant security conditions change.

Examples include:

- Identity deactivation
- Device revocation
- Device compliance failure
- Session expiration
- Policy modification
- Increased security risk
- Credential compromise

A previously issued grant should not be treated as permanently valid.

The examples provide explicit grant expiration and revocation mechanisms.

A production deployment should connect these mechanisms to event-driven revocation, identity-provider session controls, resource gateways, and endpoint-management events.

## 10. Implementation Architecture

The five source files implement the same security domain through different engineering approaches.

### 10.1 Python: Repository-style workflow simulation

The Python implementation emphasizes domain modelling and testability.

| Component | Responsibility |
|---|---|
| `IdentityRegistry` | Identity registration and authentication |
| `DeviceRegistry` | Device ownership and compliance |
| `PolicyDecisionPoint` | Access-policy evaluation |
| `PolicyEnforcementPoint` | Request enforcement and grant issuance |
| `AccessGrant` | Scoped, short-lived authorization |
| `SecurityMonitor` | Audit aggregation |

Python dataclasses represent security entities. Enums constrain domain states. Dictionaries provide efficient identifier-based lookup.

The automated tests cover:

- Authorized identities
- Unauthorized roles
- Device ownership violations
- Excessive risk
- Unauthorized operations
- Grant revocation
- Expired device verification
- Unknown identities

Execution:

`python zero_trust.py`

The implementation uses only the Python standard library.

### 10.2 JavaScript: Event-driven security evaluation

The JavaScript implementation emphasizes asynchronous identity verification and event-driven monitoring.

Its primary components are:

| Component | Responsibility |
|---|---|
| `IdentityService` | Asynchronous identity authentication |
| `DeviceService` | Device compliance verification |
| `ResourceRegistry` | Resource registration |
| `RiskEngine` | Contextual risk calculation |
| `PolicyDecisionPoint` | Policy evaluation |
| `GrantService` | Grant issuance and revocation |
| `AccessController` | Event-driven enforcement |
| `SecurityMonitor` | Security event collection |

Node.js `EventEmitter` publishes access-evaluation and access-denial events.

Maps provide efficient registry lookups. Sets provide efficient role and permission membership checks.

Asynchronous authentication is represented using Promise-based operations.

The implementation demonstrates:

- Event-driven access monitoring
- Asynchronous identity verification
- Explicit access-denial events
- Contextual policy evaluation
- Grant revocation
- Security assertions

Execution:

`node zero_trust.js`

The implementation requires Node.js 18 or later.

### 10.3 C++17: Governance and authorization engine

The C++ implementation emphasizes strongly typed domain modelling and deterministic policy evaluation.

Its principal classes are:

| Component | Responsibility |
|---|---|
| `IdentityRegistry` | Identity lookup and lifecycle |
| `DeviceRegistry` | Device verification and revocation |
| `ResourceRegistry` | Protected resource management |
| `RiskEngine` | Risk calculation |
| `PolicyDecisionPoint` | Authorization decisions |
| `PolicyEnforcementPoint` | Grant management and enforcement |

The implementation uses:

- Enumerations for security states
- Structures for domain entities
- `std::map` for registry management
- `std::set` for authorization membership
- `std::count_if` for audit-related aggregation
- Exceptions for invalid security operations
- Explicit assertions for testing

The implementation also validates stale request context and grant scope.

Compilation:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic zero_trust.cpp -o zero_trust`

Execution:

`./zero_trust`

The implementation uses no external libraries.

### 10.4 Java 17: Enterprise security governance

The Java implementation emphasizes domain separation, immutable policy definitions, service boundaries, and enterprise-oriented state management.

Its components include:

| Component | Responsibility |
|---|---|
| `IdentityService` | Identity authentication and deactivation |
| `DeviceService` | Managed-device verification |
| `ResourceService` | Resource registration |
| `AccessPolicy` | Immutable authorization rules |
| `RiskAssessment` | Risk evaluation interface |
| `PolicyDecisionService` | Policy Decision Point |
| `GrantService` | Scoped grant lifecycle |
| `AuditService` | Security event storage |
| `AccessEnforcementService` | Policy Enforcement Point |

Java records model immutable domain values.

Interfaces separate risk assessment from policy evaluation.

Concurrent maps support concurrent registry access. Copy-on-write audit storage provides snapshot-oriented access for the demonstration.

The program uses custom exceptions to distinguish security and policy failures.

Compilation:

`javac --release 17 ZeroTrustArchitecture.java`

Execution:

`java ZeroTrustArchitecture`

The implementation requires Java 17 and has no third-party dependencies.

### 10.5 PostgreSQL: Relational Zero Trust management

The PostgreSQL implementation models the security architecture as a relational system.

| Table | Purpose |
|---|---|
| `departments` | Organizational boundaries |
| `identities` | Identity information |
| `roles` | Organizational security roles |
| `identity_roles` | Identity-role assignments |
| `devices` | Registered devices |
| `resources` | Protected resources |
| `access_policies` | Resource-specific policies |
| `policy_allowed_roles` | Authorized roles |
| `policy_allowed_actions` | Authorized operations |
| `authentication_events` | Authentication history |
| `access_requests` | Requested resource operations |
| `access_evaluations` | Policy decisions |
| `access_grants` | Short-lived authorization grants |
| `audit_events` | Security activity history |

The database includes:

- Primary and foreign keys
- Unique constraints
- Check constraints
- Enum types
- Performance-oriented indexes
- Database triggers
- Stored functions
- Stored procedures
- Reporting views
- Common Table Expressions
- Transactions

The `evaluate_access` function performs policy evaluation and creates an evaluation record.

The `issue_access_grant` procedure issues grants only for ALLOW decisions and checks their scope against the evaluated request.

The `validate_access_grant` function verifies the identity, device, resource, action, status, and expiration time.

The `revoke_access_grant` procedure records grant revocation and generates an audit event.

The trigger `trg_grant_issuance` prevents a grant from being issued against a denied evaluation or with a scope that differs from the original request.

The trigger `trg_device_revocation` prevents silent reactivation of revoked devices.

Execution:

`psql -U postgres -d zero_trust_db -f zero_trust.sql`

The script creates its own schema and sample data. It requires PostgreSQL with support for `gen_random_uuid()`.

## 11. Security Terminology and Distinctions

Several mechanisms participate in Zero Trust but perform different functions.

| Mechanism | Primary function | Security boundary |
|---|---|---|
| Identity management | Manages organizational identities | Identity lifecycle |
| Authentication | Verifies identity | Authentication boundary |
| MFA | Strengthens authentication | Authentication assurance |
| RBAC | Assigns permissions through roles | Authorization |
| ABAC | Evaluates identity, device, resource and context attributes | Authorization |
| Device management | Evaluates endpoint compliance | Endpoint security |
| Risk assessment | Estimates contextual security risk | Decision support |
| PDP | Determines whether a request is permitted | Policy decision |
| PEP | Enforces the authorization decision | Resource access |
| Access grant | Represents limited authorization | Session or capability |
| Continuous evaluation | Reassesses existing access | Ongoing authorization |
| Audit logging | Records security events | Accountability |

The relationship between these components is essential.

Authentication does not replace authorization. Device compliance does not replace identity verification. Network security does not establish resource permission. A successful policy decision does not eliminate the need for enforcement.

## 12. Failure Conditions and Security Responses

| Failure condition | Expected response |
|---|---|
| Unknown identity | DENY |
| Disabled identity | DENY |
| Invalid device ownership | DENY |
| Revoked device | DENY |
| Non-compliant device | DENY |
| Stale device verification | DENY |
| Missing resource policy | DENY |
| Unauthorized role | DENY |
| Unauthorized operation | DENY |
| Excessive risk | DENY |
| Insufficient authentication assurance | STEP_UP |
| Missing required MFA | STEP_UP |
| Expired grant | DENY |
| Revoked grant | DENY |
| Incorrect grant scope | DENY |
| Stale request context | DENY |

Security enforcement should fail closed when mandatory identity, device, or policy information is unavailable.

A production deployment must distinguish unavailable security infrastructure from ordinary policy rejection and implement controlled recovery without silently granting access.

## 13. Performance and Scalability

The implementations use identifier-based maps and dictionaries for frequent identity, device, and resource lookups.

Expected average lookup complexity:

| Operation | Expected complexity |
|---|---|
| Identity lookup using a hash map | O(1) |
| Device lookup using a hash map | O(1) |
| Resource lookup using a hash map | O(1) |
| Role membership using a set | O(1) |
| Permission membership using a set | O(1) |
| Full grant revocation by identity | O(n) |
| Full audit aggregation | O(n) |

These are expected complexities for hash-based implementations, not guaranteed worst-case bounds.

The relational implementation uses indexes on identity, resource, policy, decision, and timestamp columns.

For large deployments, further engineering considerations include:

- Database connection pooling
- Partitioned audit tables
- Event-stream processing
- Distributed policy caches
- Cache invalidation
- Concurrent grant revocation
- Policy versioning
- Asynchronous telemetry ingestion
- Rate limiting
- Resource-level authorization gateways

Authorization caches must not allow revoked identities, revoked devices, or expired policies to retain access.

## 14. Security Limitations and Production Considerations

The five implementations are educational security models. They demonstrate authorization and enforcement logic but do not constitute a complete production Zero Trust deployment.

Important production requirements include:

### Identity infrastructure

Use a trusted identity provider, secure authentication protocols, credential lifecycle management, MFA, and phishing-resistant authentication.

### Device security

Integrate with endpoint management, device certificates, endpoint detection, compliance reporting, and device revocation mechanisms.

### Network and resource enforcement

Apply resource-level access enforcement rather than relying exclusively on perimeter firewalls or network segmentation.

### Cryptographic protection

Use TLS for communications, secure key management, protected credential storage, and authenticated service-to-service communication.

### Session security

Use cryptographically protected session credentials, secure token validation, short expiration periods, replay protection, and immediate revocation mechanisms.

The example grant identifiers are not production authentication tokens. They must not be treated as independently verifiable credentials.

### Database security

The PostgreSQL demonstration does not implement production tenant isolation or comprehensive database role management.

Production deployments should separate database ownership from application access, apply restricted execution privileges, protect audit records, and configure row-level security where required.

### Audit integrity

Audit events should be protected against unauthorized modification and deletion. High-assurance deployments may require centralized logging, cryptographic integrity verification, and independent retention controls.

### Risk assessment

The demonstration uses fixed risk weights. Production risk engines require validated telemetry, calibrated thresholds, false-positive management, and documented policy decisions.

## 15. Practical End-to-End Scenario

Consider an organization protecting a restricted Security Intelligence Repository.

A security analyst requests permission to read the repository.

The system performs the following operations:

1. The identity provider authenticates the analyst.
2. The identity service verifies that the account is active.
3. The device service verifies the registered workstation.
4. The device must be compliant and managed.
5. The resource registry identifies the requested repository.
6. The risk engine evaluates the network and request context.
7. The PDP checks the analyst's role.
8. The PDP verifies the requested READ operation.
9. The PDP checks authentication assurance and department restrictions.
10. The PDP evaluates the risk threshold.
11. The PEP receives the decision.
12. If the decision is ALLOW, the system creates a scoped, short-lived grant.
13. The resource boundary validates the grant.
14. The audit system records the access decision.
15. Subsequent requests remain subject to expiration, revocation, and applicable authorization checks.

If the same analyst uses an unmanaged device, access is denied.

If an ordinary employee requests the restricted repository, access is denied because the assigned role is not authorized.

If the analyst's device becomes compromised, the device can be revoked and subsequent access requests rejected.

This demonstrates the central relationship between identity-centric security, least privilege, contextual verification, policy evaluation, and continuous enforcement.```
