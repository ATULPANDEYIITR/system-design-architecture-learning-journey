# Authorization Management System: RBAC, ABAC, and Permissions

## 1. Technical Scope

This project implements an enterprise authorization system using three related but distinct concepts:

- Role-Based Access Control (RBAC)
- Attribute-Based Access Control (ABAC)
- Permission-based access management

The implementations demonstrate how access decisions are made, how permissions are assigned, how organizational roles are inherited, and how contextual conditions influence authorization.

The system uses a document-management scenario involving employees, managers, administrators, security administrators, and classified organizational documents.

The five implementations provide different engineering perspectives:

| Implementation | Primary engineering perspective |
|---|---|
| Python | Authorization simulation, domain modeling, and testing |
| JavaScript | Asynchronous policy evaluation and event-driven auditing |
| C++17 | Efficient authorization and policy evaluation |
| Java 17 | Enterprise domain modeling and service architecture |
| PostgreSQL | Relational authorization management and database enforcement |

## 2. Authentication and Authorization

Authentication and authorization are separate security processes.

**Authentication** establishes the identity of an entity attempting to access a system.

Examples include:

- Password authentication
- Multi-factor authentication
- Certificate-based authentication
- Single sign-on
- Hardware security keys

**Authorization** determines what an authenticated identity is permitted to do.

For example, an authenticated employee might be allowed to read a financial document but prohibited from deleting it.

The distinction is:

| Authentication | Authorization |
|---|---|
| Verifies identity | Determines access rights |
| Establishes who is requesting access | Determines what the requester can do |
| Uses credentials and authentication factors | Uses permissions, roles, policies, and attributes |
| Produces an authenticated identity | Produces an access decision |

Authentication does not automatically grant permission to access resources.

## 3. Permission-Based Access Control

A permission represents an allowed operation on a particular resource type.

A permission can be modeled as:

`Permission = (Resource, Action)`

Examples:

| Resource | Action | Permission |
|---|---|---|
| Document | Read | document:read |
| Document | Update | document:update |
| Document | Delete | document:delete |
| Employee record | Read | employee:read |
| Employee record | Update | employee:update |
| System configuration | Manage | system:manage |

A permission is a capability used by an authorization system.

Permissions can be assigned directly to identities, groups, roles, or other security principals depending on the access-control architecture.

This project primarily assigns permissions to roles through RBAC.

Permission assignment and permission evaluation are different operations:

- Assignment establishes an entitlement.
- Evaluation determines whether that entitlement permits a particular request under applicable restrictions.

A permission should not be interpreted as unrestricted access to every resource of the same general category.

## 4. Role-Based Access Control (RBAC)

### 4.1 Definition

Role-Based Access Control assigns permissions to roles and assigns roles to users.

Instead of individually maintaining permissions for every employee, administrators create organizational roles.

For example:

| Role | Permissions |
|---|---|
| EMPLOYEE | document:read |
| MANAGER | document:update |
| ADMIN | document:delete |
| SECURITY_ADMIN | document:read |

The relationship is:

`User → Role → Permission → Resource Operation`

An employee receives the permissions associated with their assigned roles.

### 4.2 Role Assignment

The RBAC implementation separates:

- User identity
- Role definition
- Role assignment
- Permission definition
- Role-permission association

A user may possess multiple roles.

For example:

`U001 → EMPLOYEE`

`U002 → EMPLOYEE + MANAGER`

Multiple assignments allow organizational responsibilities to be represented without duplicating permission definitions.

### 4.3 Role Inheritance

Role inheritance allows one role to inherit permissions from another role.

The project implements:

`MANAGER → EMPLOYEE`

This means a manager inherits the employee permissions while retaining the permissions assigned directly to the manager role.

The effective permission set is the union of permissions from all directly assigned and inherited roles.

A recursive traversal calculates the effective roles.

The implementations also reject cyclic inheritance.

For example:

`A → B → C → A`

This relationship is invalid because it introduces a cycle into the role hierarchy.

A visited set prevents repeated traversal and supports efficient permission resolution.

### 4.4 Advantages and Limitations

Advantages:

- Centralized permission management
- Reduced administrative duplication
- Consistent organizational access
- Easier employee onboarding and offboarding
- Clear separation of responsibilities

Limitations:

- Large role catalogs can become difficult to maintain.
- Users may accumulate unnecessary roles.
- Organizational roles may not represent contextual security requirements.
- Role explosion can occur when every department, resource category, and responsibility requires a separate role.

RBAC is particularly useful when access requirements are relatively stable and aligned with organizational responsibilities.

## 5. Attribute-Based Access Control (ABAC)

### 5.1 Definition

ABAC evaluates access using attributes associated with:

1. Subject
2. Resource
3. Environment
4. Requested operation

An attribute represents a property relevant to an authorization decision.

A general authorization request can be represented as:

`Request = (Subject, Resource, Action, Environment)`

### 5.2 Subject Attributes

Subject attributes describe the requesting identity.

Examples implemented in the project:

- User ID
- Department
- Security clearance
- Account status

Additional enterprise attributes may include:

- Employment status
- Organizational position
- Contract type
- Geographic location
- Identity assurance level

### 5.3 Resource Attributes

Resource attributes describe the protected object.

Examples:

- Resource ID
- Resource type
- Owner
- Department
- Classification level
- Sensitivity

The project uses document classifications from zero to five.

| Classification | Numeric level |
|---|---:|
| Public | 0 |
| Internal | 1 |
| Confidential | 2 |
| Restricted | 3 |
| Secret | 4 |
| Top Secret | 5 |

A subject must possess sufficient clearance to access a resource under the classification policy.

### 5.4 Environment Attributes

Environment attributes describe the circumstances surrounding an access request.

The implementations use:

- Request hour
- MFA verification
- Trusted device
- Network zone

An administrator may possess the permission to delete documents but still be denied when attempting deletion from an untrusted device.

This demonstrates that authorization can depend on conditions beyond the identity's assigned role.

### 5.5 ABAC Evaluation

An example policy is:

`Subject.clearance >= Resource.classification`

Another policy is:

`Environment.mfa_verified = true`

A third policy is:

`Environment.network_zone = INTERNAL`

A complex authorization condition can combine several attributes.

For example:

`ActiveUser AND SufficientClearance AND MFA AND TrustedDevice`

ABAC supports more granular authorization than role assignment alone.

### 5.6 Policy Evaluation

The Python, JavaScript, C++, and Java implementations use policy objects containing:

- Policy identifier
- Resource type
- Requested action
- Effect
- Evaluation condition

The JavaScript implementation uses predicate functions and asynchronous request processing.

The C++ implementation uses `std::function` to represent policy conditions.

The Java implementation uses `Predicate<PolicyInput>`.

The Python implementation separates policy definitions into classes.

The PostgreSQL implementation stores policy definitions and attribute conditions relationally.

## 6. RBAC and ABAC: Technical Differences

| Characteristic | RBAC | ABAC |
|---|---|---|
| Main decision basis | Assigned roles | Attributes and conditions |
| Permission management | Role-permission mapping | Attribute-based policies |
| Identity requirements | Role membership | Subject attributes |
| Resource requirements | Resource type and permission | Resource attributes |
| Context awareness | Not inherent | Native capability |
| Policy complexity | Usually simpler | Potentially more complex |
| Administrative overhead | Role management | Policy and attribute management |
| Typical use | Organizational permissions | Context-sensitive access |

RBAC and ABAC are complementary rather than mutually exclusive.

A hybrid authorization system can use RBAC to establish baseline entitlements and ABAC to apply contextual restrictions.

For example:

1. An employee receives `document:read` through the EMPLOYEE role.
2. The requested document is classified as CONFIDENTIAL.
3. The employee has insufficient clearance.
4. The authorization engine denies the request.

The role establishes the permission entitlement, while the attribute policy determines whether the entitlement is applicable to the requested resource.

## 7. Authorization Decision Architecture

The implemented systems follow this general workflow:

    Access Request
          |
          v
    Validate Request
          |
          v
    Identify Subject and Resource
          |
          v
    Check Account Status
          |
          v
    Resolve RBAC Permissions
          |
          v
    Evaluate Applicable ABAC Policies
          |
          v
    Apply Explicit Deny Precedence
          |
          v
    Calculate Authorization Decision
          |
          v
    Record Audit Event
          |
          v
    Return ALLOW or DENY

The decision engine distinguishes:

- Invalid request
- Unknown identity
- Unknown resource
- Inactive identity
- Missing permission
- Failed attribute condition
- Explicit denial
- Successful authorization

A denial is the default outcome when the engine cannot establish that access is permitted.

## 8. Policy Effects and Conflict Resolution

The project implements two policy effects:

| Effect | Meaning |
|---|---|
| ALLOW | Grants access when applicable requirements are satisfied |
| DENY | Explicitly prohibits access |

An explicit deny takes precedence over an allow.

For example:

- Policy A allows document deletion for administrators.
- Policy B denies deletion when MFA is missing.
- The administrator has the document deletion permission.
- MFA is not verified.
- The final decision is DENY.

This is an important security property.

The implementations also deny access when applicable required ABAC conditions fail.

The policy evaluation model in the source files uses an AND-based interpretation for applicable conditions. It is a deliberately defined authorization model rather than a universal interpretation of every ABAC policy language.

The SQL implementation supports condition groups, with conditions inside a group evaluated using AND. More advanced policy languages can support explicit Boolean expressions, nested groups, and separate policy-combining algorithms.

## 9. Python Implementation

### 9.1 Architecture

The Python implementation uses dataclasses and classes to represent authorization entities.

Important components:

| Component | Responsibility |
|---|---|
| Permission | Defines resource-action capabilities |
| User | Represents an identity |
| Resource | Represents a protected object |
| RequestContext | Represents environment attributes |
| RoleManager | Manages role assignments and inheritance |
| ABACPolicy | Defines attribute-based conditions |
| AuthorizationEngine | Evaluates requests |
| Decision | Represents an authorization outcome |

### 9.2 Role Management

The `RoleManager` maintains:

- Role-to-permission mappings
- Role inheritance
- User-to-role assignments

The `effective_roles()` method calculates inherited roles using a stack and visited set.

The `effective_permissions()` method calculates the complete permission set.

### 9.3 Policy Evaluation

The policy classes implement different conditions:

- `DepartmentPolicy`
- `ClassificationPolicy`
- `MFARequiredPolicy`
- `TrustedNetworkPolicy`
- `WorkingHoursPolicy`
- `OwnerPolicy`

The authorization engine evaluates applicable policies and records the resulting decision.

### 9.4 Audit and Testing

Audit records contain:

- Subject ID
- Resource ID
- Action
- Decision
- Reason
- Matched policies
- Timestamp

The script includes executable unit tests for:

- Successful owner access
- Classification restrictions
- Role inheritance
- Unknown users
- MFA requirements
- Invalid clearance
- Cyclic inheritance

The implementation uses standard-library logging, JSON serialization, dataclasses, enums, and unittest.

## 10. JavaScript Implementation

### 10.1 Event-Driven Architecture

The JavaScript implementation uses Node.js capabilities to model authorization as an event-driven service.

Its primary components are:

- `Subject`
- `ProtectedResource`
- `RoleRegistry`
- `Policy`
- `AuthorizationEngine`

The role registry uses `Map` for role definitions and `Set` for permissions and assignments.

These structures provide efficient membership checking and avoid duplicate role or permission entries.

### 10.2 Asynchronous Authorization

The authorization engine exposes an asynchronous `authorize()` method.

Applicable policies are evaluated through `Promise.all()`.

This demonstrates concurrent policy evaluation.

The implementation uses `EventEmitter` to publish authorization events.

An audit listener receives the resulting decision without coupling the listener to the internal policy-evaluation process.

### 10.3 Event Records

Each audit event contains:

- Unique event identifier
- Subject identifier
- Resource identifier
- Requested action
- Decision
- Explanation
- Timestamp

The example uses `crypto.randomUUID()` to generate event identifiers.

### 10.4 Failure Handling

The implementation validates:

- Identity identifiers
- Resource identifiers
- Classification levels
- Role names
- Policy definitions
- Environment values

A failed policy condition does not result in an automatic grant.

For production deployment, event listeners should not be allowed to disrupt the authorization response. Audit delivery should use a durable event-processing mechanism.

## 11. C++17 Implementation

### 11.1 Architecture

The C++ implementation emphasizes domain modeling and efficient in-memory policy evaluation.

Important structures include:

| Structure | Purpose |
|---|---|
| Permission | Resource-action pair |
| Subject | Requesting identity |
| Resource | Protected object |
| Environment | Request context |
| AuthorizationRequest | Complete request |
| PolicyResult | Evaluation result |
| AuditRecord | Historical decision |

### 11.2 Data Structures

The implementation uses:

- `std::map` for ordered role and identity registries
- `std::set` for unique permissions and roles
- `std::vector` for policy and audit collections
- `std::function` for policy predicates
- `std::unordered_map` as an available alternative for hash-based registries

The role hierarchy is traversed iteratively.

The authorization engine evaluates applicable policies before determining the final result.

### 11.3 Performance

For a role hierarchy containing V roles and E inheritance relationships, graph traversal has approximately:

`O(V + E)`

Effective permission calculation also depends on the total number of permissions associated with the visited roles.

A straightforward policy evaluation over P policies has:

`O(P)`

The implementation favors straightforward correctness over advanced caching.

For high-volume deployments, policy indexes, immutable snapshots, and carefully invalidated decision caches can reduce repeated work.

### 11.4 Error Handling

The implementation uses:

- `std::invalid_argument`
- `std::runtime_error`
- Exception handling
- Input validation
- Assertions through executable test conditions

The standard library is sufficient for the complete implementation.

## 12. Java 17 Implementation

### 12.1 Enterprise Domain Architecture

The Java implementation separates domain objects, services, policy definitions, and audit records.

Important components:

| Component | Responsibility |
|---|---|
| Role | Represents a security role |
| Permission | Represents an entitlement |
| RoleService | Manages roles and assignments |
| AccessPolicy | Represents an ABAC policy |
| PolicyInput | Provides evaluation attributes |
| AuthorizationService | Processes authorization requests |
| AuditService | Maintains audit events |

### 12.2 Java Records

Java records represent immutable domain data.

Examples include:

- `Subject`
- `ProtectedResource`
- `Environment`
- `Permission`
- `AuthorizationRequest`
- `AuthorizationResult`
- `AuditEvent`

Immutable request and decision objects reduce accidental state modification during evaluation.

### 12.3 Service Separation

`RoleService` manages role relationships independently of the authorization service.

`AuthorizationService` coordinates identity lookup, resource lookup, RBAC evaluation, and ABAC policy evaluation.

`AuditService` records decisions.

This separation supports testing, maintenance, and independent changes to authorization components.

### 12.4 Enterprise Considerations

The implementation uses concurrent collections for identity and role registries.

Policy evaluation uses streams and predicate objects.

The audit service returns immutable snapshots.

A production implementation should also define explicit synchronization or immutable policy snapshots for concurrent policy updates.

## 13. PostgreSQL Implementation

### 13.1 Relational Architecture

The PostgreSQL implementation stores authorization data in a dedicated `authorization` schema.

The principal relationships are:

    Departments
        |
        v
    Users
        |
        +------ User_Roles
                    |
                    v
                  Roles
                    |
                    v
             Role_Inheritance
                    |
                    v
             Role_Permissions
                    |
                    v
               Permissions

    Users
        |
        v
    Authorization_Requests
        |
        +------ Resources
        |
        v
    Authorization_Decisions
        |
        v
    Decision_Policies

### 13.2 Database Tables

| Table | Purpose |
|---|---|
| departments | Organizational departments |
| users | User identities and attributes |
| roles | Role definitions |
| role_inheritance | Role hierarchy |
| user_roles | User-role assignments |
| resources | Protected resources |
| permissions | Resource-action definitions |
| role_permissions | Role-permission assignments |
| policies | ABAC policy definitions |
| policy_conditions | Policy attribute conditions |
| authorization_requests | Incoming access requests |
| authorization_decisions | Final decisions |
| decision_policies | Policy evaluation history |
| permission_change_log | Permission modification history |

### 13.3 Referential Integrity

Primary keys uniquely identify records.

Foreign keys maintain relationships between identities, roles, permissions, resources, and decisions.

Unique constraints prevent duplicate usernames, role names, resource keys, and permission definitions.

Check constraints enforce valid classification levels and request hours.

Indexes improve lookups involving:

- User-role assignments
- Role-permission relationships
- Resource ownership
- Resource types
- Authorization history
- Policy lookup

### 13.4 Recursive Role Resolution

The `get_effective_roles()` function uses a recursive CTE.

The query begins with directly assigned roles and recursively retrieves inherited parent roles.

The `UNION` operation prevents duplicate role entries.

The `get_effective_permissions()` function joins the resulting role set with role permissions.

This approach calculates inherited entitlements directly from relational data.

### 13.5 ABAC Evaluation

The `evaluate_condition()` function implements:

- EQUALS
- NOT_EQUALS
- GREATER_THAN
- GREATER_THAN_OR_EQUAL
- LESS_THAN
- IN

The function validates numeric comparisons before evaluating them.

The `evaluate_policy()` function retrieves subject, resource, and request attributes from trusted database records.

It evaluates conditions grouped by `condition_group`.

Conditions within the same group are combined using AND, while the implementation combines groups using AND as well.

### 13.6 Central Authorization Function

`authorize_request()` performs the main database authorization workflow.

It:

1. Retrieves the request.
2. Identifies the subject and resource.
3. Checks account and resource status.
4. Resolves effective RBAC permissions.
5. Evaluates applicable ABAC policies.
6. Detects explicit deny decisions.
7. Determines the final authorization result.
8. Persists the decision.
9. Stores policy evaluation outcomes.

The function returns the decision, explanation, and number of matched policies.

### 13.7 Triggers

Two triggers maintain permission-change history.

`trg_permission_grant` records newly assigned permissions.

`trg_permission_revoke` records removed permissions.

A separate trigger prevents cyclic role inheritance.

Database triggers enforce integrity independently of application-level validation.

### 13.8 Row-Level Security

The SQL script includes a resource-level Row-Level Security example.

The policy restricts resource visibility to the resource owner or a user in the resource's department.

This is a database enforcement mechanism rather than a replacement for application-level authorization.

RLS requires careful deployment configuration:

- Application database roles must have appropriate privileges.
- Superuser and `BYPASSRLS` privileges must be controlled.
- Session identity must come from a trusted application layer.
- Clients must not be permitted to choose arbitrary identity context.
- Table owners and administrative access must be reviewed.

The example demonstrates the mechanism. A production system must also configure restricted database roles and a trustworthy identity propagation mechanism.

## 14. Practical Authorization Scenario

Consider an organization with four users.

| User | Department | Clearance | Role |
|---|---|---:|---|
| U001 | Finance | 2 | EMPLOYEE |
| U002 | Finance | 4 | MANAGER |
| U003 | Security | 5 | SECURITY_ADMIN |
| U004 | IT | 5 | ADMIN |

The organization maintains three documents.

| Resource | Owner | Department | Classification |
|---|---|---|---:|
| DOC001 | U001 | Finance | 2 |
| DOC002 | U002 | Finance | 4 |
| DOC003 | U003 | Security | 5 |

The authorization system must evaluate more than the user's role.

Examples:

**Scenario A: Employee reads an internal document**

- User: U001
- Resource: DOC001
- Action: read
- Department: Finance
- Clearance: 2
- Classification: 2

Expected decision: ALLOW.

**Scenario B: Employee attempts to read a restricted document**

- User: U001
- Resource: DOC003
- Action: read
- Clearance: 2
- Classification: 5

Expected decision: DENY.

**Scenario C: Administrator deletes a document**

- User: U004
- Resource: DOC001
- Action: delete
- MFA: verified
- Network: internal
- Device: trusted
- Time: 10:00

Expected decision: ALLOW.

**Scenario D: Administrator attempts deletion from an untrusted environment**

- User: U004
- Resource: DOC001
- Action: delete
- MFA: not verified
- Network: external
- Device: untrusted
- Time: 22:00

Expected decision: DENY.

These examples demonstrate the distinction between having a permission and satisfying the complete authorization requirements.

## 15. Security Controls and Operational Requirements

An enterprise authorization system should implement the following controls.

| Security control | Purpose |
|---|---|
| Least privilege | Limit permissions to necessary operations |
| Default deny | Prevent access without an established grant |
| Separation of duties | Prevent conflicting responsibilities |
| Role review | Identify excessive or outdated assignments |
| Permission revocation | Remove obsolete entitlements |
| MFA | Strengthen identity assurance |
| Attribute validation | Prevent invalid policy inputs |
| Explicit deny | Enforce restrictive conditions |
| Audit logging | Support investigation and accountability |
| Database constraints | Maintain authorization data integrity |
| Row-Level Security | Enforce database-level visibility restrictions |
| Secure administration | Protect role and policy modifications |

### 15.1 Least Privilege

Users should receive only the permissions required for their responsibilities.

An employee who needs document-reading access should not automatically receive document deletion privileges.

### 15.2 Separation of Duties

Certain operations should require different identities or approval authorities.

For example, the person creating a sensitive financial transaction may not be permitted to approve that same transaction.

### 15.3 Permission Revocation

Removing a user-role assignment or role-permission association should immediately affect subsequent authorization decisions.

Cached decisions must be invalidated when relevant identity, role, resource, or policy data changes.

### 15.4 Audit Integrity

Authorization logs should be protected from unauthorized modification.

A production implementation should consider:

- Append-only audit storage
- Restricted administrative access
- Centralized logging
- Timestamp synchronization
- Correlation identifiers
- Retention policies
- Tamper detection

Sensitive authentication credentials, access tokens, and unnecessary personal information should not be included in authorization logs.

## 16. Performance and Scalability

Authorization performance depends on several variables:

- Number of users
- Number of roles
- Number of inherited role relationships
- Number of permissions
- Number of active policies
- Number of policy conditions
- Frequency of authorization requests
- Complexity of attribute retrieval

The implementations use different optimization strategies.

| Implementation | Performance consideration |
|---|---|
| Python | Set-based permission lookup and iterative role traversal |
| JavaScript | Map/Set lookup and asynchronous policy evaluation |
| C++17 | Ordered STL containers and callable policy predicates |
| Java 17 | Concurrent registries and immutable domain records |
| PostgreSQL | Recursive CTEs, relational indexes, and database-side evaluation |

### 16.1 Caching

Authorization decisions can be cached when the policy model permits it.

A suitable cache key must account for all relevant decision inputs, including:

- Subject identity
- Resource identity
- Requested action
- Relevant subject attributes
- Relevant resource attributes
- Relevant environment attributes
- Policy version
- Role and permission version

A cache must not reuse a successful decision after a relevant permission or policy change.

Short-lived caching and explicit invalidation are preferable to indefinite caching.

### 16.2 Policy Optimization

For systems with thousands of policies, evaluating every policy for every request is inefficient.

Useful optimizations include:

- Indexing policies by resource type and action
- Precomputing effective permissions
- Reducing repeated attribute retrieval
- Using immutable policy snapshots
- Separating frequently evaluated policies
- Monitoring policy evaluation latency

## 17. Limitations of the Implementations

The five implementations are executable educational authorization models, not complete identity-management platforms.

The following limitations are important.

1. Authentication is outside the implemented authorization boundary.
2. User and resource data are stored in memory in the application implementations.
3. The sample policies use a deliberately simplified Boolean evaluation model.
4. The application examples do not implement distributed policy synchronization.
5. The examples do not provide a complete administrative interface.
6. The sample audit implementations are not tamper-proof.
7. The SQL example requires production-specific database role and privilege configuration.
8. The SQL condition model does not implement a complete general-purpose policy language.
9. The examples do not implement a full policy information point or distributed policy decision architecture.
10. Production systems require concurrency controls, policy versioning, secure identity propagation, monitoring, and operational recovery procedures.

## 18. Final Conceptual Distinctions

| Concept | Primary responsibility |
|---|---|
| Authentication | Establishes the identity of the requester |
| Permission | Defines an allowed resource operation |
| RBAC | Associates permissions with organizational roles |
| Role inheritance | Derives permissions through role relationships |
| ABAC | Evaluates attributes and contextual conditions |
| Policy | Defines authorization rules |
| Policy evaluation | Determines whether policy conditions are satisfied |
| Authorization | Produces an access decision |
| Audit logging | Records authorization activity |
| Row-Level Security | Enforces database-level access restrictions |

The central relationship is:

**RBAC establishes role-based entitlements. ABAC evaluates contextual restrictions. Permissions define available operations. The authorization engine combines these mechanisms to determine whether a particular request should be allowed or denied.**
