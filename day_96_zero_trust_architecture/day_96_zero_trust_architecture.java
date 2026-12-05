import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.stream.Collectors;

/*
 * Zero Trust Architecture
 * Identity-centric security and least privilege.
 *
 * Java 17
 * No third-party dependencies.
 *
 * Enterprise-oriented implementation:
 * - Explicit security domain types
 * - Identity lifecycle management
 * - Device compliance management
 * - Authentication assurance
 * - Attribute-based authorization
 * - Policy Decision Point
 * - Policy Enforcement Point
 * - Approval-independent security decisions
 * - Short-lived access grants
 * - Continuous authorization
 * - Audit events
 * - Security policy validation
 */

// ============================================================
// 1. Domain enums
// ============================================================

enum UserRole {
    EMPLOYEE,
    SECURITY_ANALYST,
    ADMINISTRATOR,
    SERVICE_ACCOUNT
}

enum DeviceStatus {
    COMPLIANT,
    NON_COMPLIANT,
    REVOKED
}

enum AuthenticationLevel {
    PASSWORD(1),
    MFA(2),
    PHISHING_RESISTANT(3);

    private final int level;

    AuthenticationLevel(int level) {
        this.level = level;
    }

    public int level() {
        return level;
    }
}

enum ResourceSensitivity {
    PUBLIC,
    INTERNAL,
    CONFIDENTIAL,
    RESTRICTED
}

enum Permission {
    READ,
    WRITE,
    DELETE,
    EXECUTE
}

enum AccessDecision {
    ALLOW,
    DENY,
    STEP_UP
}

// ============================================================
// 2. Custom exceptions
// ============================================================

class SecurityException extends RuntimeException {
    public SecurityException(String message) {
        super(message);
    }
}

class PolicyException extends RuntimeException {
    public PolicyException(String message) {
        super(message);
    }
}

// ============================================================
// 3. Domain records
// ============================================================

record Identity(
    String id,
    String username,
    UserRole role,
    String department,
    AuthenticationLevel authenticationLevel,
    boolean active,
    boolean mfaVerified
) {
    Identity {
        requireText(id, "Identity ID");
        requireText(username, "Username");
        Objects.requireNonNull(role);
        Objects.requireNonNull(department);
        Objects.requireNonNull(authenticationLevel);
    }

    private static void requireText(String value, String field) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException(
                field + " cannot be empty"
            );
        }
    }
}

record Resource(
    String id,
    String name,
    String ownerDepartment,
    ResourceSensitivity sensitivity
) {
    Resource {
        Objects.requireNonNull(id);
        Objects.requireNonNull(name);
        Objects.requireNonNull(ownerDepartment);
        Objects.requireNonNull(sensitivity);

        if (id.isBlank() || name.isBlank()) {
            throw new IllegalArgumentException(
                "Invalid resource"
            );
        }
    }
}

record AccessContext(
    String sourceIp,
    String location,
    int baseRisk,
    boolean knownNetwork,
    boolean impossibleTravel,
    boolean suspiciousBehavior,
    Instant requestedAt
) {
    AccessContext {
        Objects.requireNonNull(sourceIp);
        Objects.requireNonNull(location);
        Objects.requireNonNull(requestedAt);

        if (baseRisk < 0 || baseRisk > 100) {
            throw new IllegalArgumentException(
                "Risk must be between 0 and 100"
            );
        }
    }
}

record AccessDecisionResult(
    AccessDecision decision,
    String reason,
    int riskScore,
    String policyId,
    Instant evaluatedAt
) { }

record AccessGrant(
    String id,
    String identityId,
    String deviceId,
    String resourceId,
    Permission permission,
    Instant issuedAt,
    Instant expiresAt
) { }

record AuditEvent(
    Instant timestamp,
    String identityId,
    String deviceId,
    String resourceId,
    Permission permission,
    AccessDecision decision,
    String reason,
    int riskScore
) { }

// ============================================================
// 4. Device aggregate
// ============================================================

final class ManagedDevice {

    private final String id;
    private final String ownerId;
    private final boolean managed;

    private volatile DeviceStatus status;
    private volatile Instant lastVerified;

    ManagedDevice(
        String id,
        String ownerId,
        boolean managed,
        DeviceStatus status,
        Instant lastVerified
    ) {
        this.id = Objects.requireNonNull(id);
        this.ownerId = Objects.requireNonNull(ownerId);
        this.managed = managed;
        this.status = Objects.requireNonNull(status);
        this.lastVerified = Objects.requireNonNull(lastVerified);

        if (id.isBlank() || ownerId.isBlank()) {
            throw new IllegalArgumentException(
                "Invalid device identity"
            );
        }
    }

    public String id() {
        return id;
    }

    public String ownerId() {
        return ownerId;
    }

    public boolean managed() {
        return managed;
    }

    public DeviceStatus status() {
        return status;
    }

    public Instant lastVerified() {
        return lastVerified;
    }

    public synchronized void updateStatus(
        DeviceStatus newStatus
    ) {
        if (status == DeviceStatus.REVOKED) {
            throw new SecurityException(
                "Revoked devices cannot be reactivated"
            );
        }

        status = Objects.requireNonNull(newStatus);
        lastVerified = Instant.now();
    }

    public synchronized void revoke() {
        status = DeviceStatus.REVOKED;
    }
}

// ============================================================
// 5. Device registry
// ============================================================

final class DeviceService {

    private final Map<String, ManagedDevice> devices =
        new ConcurrentHashMap<>();

    public void register(ManagedDevice device) {
        ManagedDevice existing = devices.putIfAbsent(
            device.id(),
            device
        );

        if (existing != null) {
            throw new SecurityException(
                "Duplicate device registration"
            );
        }
    }

    public ManagedDevice verify(
        String deviceId,
        String identityId
    ) {
        ManagedDevice device = devices.get(deviceId);

        if (device == null) {
            throw new SecurityException("Unknown device");
        }

        if (!device.ownerId().equals(identityId)) {
            throw new SecurityException(
                "Device ownership mismatch"
            );
        }

        if (device.status() != DeviceStatus.COMPLIANT) {
            throw new SecurityException(
                "Device is not compliant"
            );
        }

        Duration age = Duration.between(
            device.lastVerified(),
            Instant.now()
        );

        if (
            age.isNegative() ||
            age.compareTo(Duration.ofMinutes(15)) > 0
        ) {
            throw new SecurityException(
                "Device verification expired"
            );
        }

        return device;
    }

    public boolean revoke(String deviceId) {
        ManagedDevice device = devices.get(deviceId);

        if (device == null) {
            return false;
        }

        device.revoke();
        return true;
    }
}

// ============================================================
// 6. Identity service
// ============================================================

final class IdentityService {

    private final Map<String, Identity> identities =
        new ConcurrentHashMap<>();

    public void register(Identity identity) {
        Identity previous = identities.putIfAbsent(
            identity.id(),
            identity
        );

        if (previous != null) {
            throw new SecurityException(
                "Identity already registered"
            );
        }
    }

    public Identity authenticate(String identityId) {
        Identity identity = identities.get(identityId);

        if (identity == null || !identity.active()) {
            throw new SecurityException(
                "Identity authentication failed"
            );
        }

        return identity;
    }

    public void deactivate(String identityId) {
        Identity identity = identities.get(identityId);

        if (identity == null) {
            throw new SecurityException("Unknown identity");
        }

        identities.put(
            identityId,
            new Identity(
                identity.id(),
                identity.username(),
                identity.role(),
                identity.department(),
                identity.authenticationLevel(),
                false,
                identity.mfaVerified()
            )
        );
    }
}

// ============================================================
// 7. Access policy
// ============================================================

record AccessPolicy(
    String id,
    String resourceId,
    Set<UserRole> allowedRoles,
    Set<Permission> permissions,
    AuthenticationLevel minimumAuthentication,
    boolean requireManagedDevice,
    boolean requireSameDepartment,
    int maximumRisk,
    Duration maximumGrantDuration
) {

    AccessPolicy {
        Objects.requireNonNull(id);
        Objects.requireNonNull(resourceId);
        Objects.requireNonNull(allowedRoles);
        Objects.requireNonNull(permissions);
        Objects.requireNonNull(minimumAuthentication);
        Objects.requireNonNull(maximumGrantDuration);

        allowedRoles = Collections.unmodifiableSet(
            EnumSet.copyOf(allowedRoles)
        );

        permissions = Collections.unmodifiableSet(
            EnumSet.copyOf(permissions)
        );

        if (id.isBlank() || resourceId.isBlank()) {
            throw new IllegalArgumentException(
                "Invalid policy identifiers"
            );
        }

        if (allowedRoles.isEmpty() || permissions.isEmpty()) {
            throw new PolicyException(
                "Policy must specify roles and permissions"
            );
        }

        if (maximumRisk < 0 || maximumRisk > 100) {
            throw new PolicyException(
                "Invalid risk threshold"
            );
        }

        if (
            maximumGrantDuration.isNegative() ||
            maximumGrantDuration.isZero() ||
            maximumGrantDuration.compareTo(
                Duration.ofHours(1)
            ) > 0
        ) {
            throw new PolicyException(
                "Grant duration must be within one hour"
            );
        }
    }
}

// ============================================================
// 8. Resource service
// ============================================================

final class ResourceService {

    private final Map<String, Resource> resources =
        new ConcurrentHashMap<>();

    public void register(Resource resource) {
        if (
            resources.putIfAbsent(resource.id(), resource) != null
        ) {
            throw new SecurityException(
                "Resource already registered"
            );
        }
    }

    public Resource get(String id) {
        Resource resource = resources.get(id);

        if (resource == null) {
            throw new SecurityException(
                "Unknown resource"
            );
        }

        return resource;
    }
}

// ============================================================
// 9. Risk assessment service
// ============================================================

interface RiskAssessment {
    int evaluate(AccessContext context);
}

final class ContextRiskAssessment implements RiskAssessment {

    @Override
    public int evaluate(AccessContext context) {
        int risk = context.baseRisk();

        if (!context.knownNetwork()) {
            risk += 10;
        }

        if ("UNKNOWN".equals(context.location())) {
            risk += 15;
        }

        if (context.impossibleTravel()) {
            risk += 30;
        }

        if (context.suspiciousBehavior()) {
            risk += 25;
        }

        return Math.min(risk, 100);
    }
}

// ============================================================
// 10. Policy Decision Point
// ============================================================

final class PolicyDecisionService {

    private final Map<String, AccessPolicy> policies =
        new ConcurrentHashMap<>();

    private final RiskAssessment riskAssessment;

    PolicyDecisionService(RiskAssessment riskAssessment) {
        this.riskAssessment = Objects.requireNonNull(
            riskAssessment
        );
    }

    public void registerPolicy(AccessPolicy policy) {
        if (
            policies.putIfAbsent(
                policy.resourceId(),
                policy
            ) != null
        ) {
            throw new PolicyException(
                "Resource already has an access policy"
            );
        }
    }

    public AccessPolicy getPolicy(String resourceId) {
        return policies.get(resourceId);
    }

    private AccessDecisionResult deny(
        String reason,
        int risk,
        String policyId
    ) {
        return new AccessDecisionResult(
            AccessDecision.DENY,
            reason,
            risk,
            policyId,
            Instant.now()
        );
    }

    public AccessDecisionResult evaluate(
        Identity identity,
        ManagedDevice device,
        Resource resource,
        Permission permission,
        AccessContext context
    ) {

        int risk = riskAssessment.evaluate(context);

        if (
            context.requestedAt().isAfter(
                Instant.now().plus(Duration.ofMinutes(1))
            ) ||
            context.requestedAt().isBefore(
                Instant.now().minus(Duration.ofMinutes(5))
            )
        ) {
            return deny("Stale request context", risk, "");
        }

        AccessPolicy policy = policies.get(resource.id());

        if (policy == null) {
            return deny("No applicable policy", risk, "");
        }

        if (!identity.active()) {
            return deny("Inactive identity", risk, policy.id());
        }

        if (
            !policy.allowedRoles().contains(identity.role())
        ) {
            return deny(
                "Role not authorized",
                risk,
                policy.id()
            );
        }

        if (!policy.permissions().contains(permission)) {
            return deny(
                "Permission not allowed",
                risk,
                policy.id()
            );
        }

        if (
            policy.requireManagedDevice() &&
            !device.managed()
        ) {
            return deny(
                "Managed device required",
                risk,
                policy.id()
            );
        }

        if (
            policy.requireSameDepartment() &&
            !identity.department().equals(
                resource.ownerDepartment()
            )
        ) {
            return deny(
                "Department boundary violation",
                risk,
                policy.id()
            );
        }

        if (risk > policy.maximumRisk()) {
            return deny(
                "Risk threshold exceeded",
                risk,
                policy.id()
            );
        }

        if (
            identity.authenticationLevel().level() <
            policy.minimumAuthentication().level()
        ) {
            return new AccessDecisionResult(
                AccessDecision.STEP_UP,
                "Stronger authentication required",
                risk,
                policy.id(),
                Instant.now()
            );
        }

        if (
            policy.minimumAuthentication().level() >=
            AuthenticationLevel.MFA.level() &&
            !identity.mfaVerified()
        ) {
            return new AccessDecisionResult(
                AccessDecision.STEP_UP,
                "MFA verification required",
                risk,
                policy.id(),
                Instant.now()
            );
        }

        return new AccessDecisionResult(
            AccessDecision.ALLOW,
            "All policy conditions satisfied",
            risk,
            policy.id(),
            Instant.now()
        );
    }
}

// ============================================================
// 11. Access grant service
// ============================================================

final class GrantService {

    private record GrantRecord(
        AccessGrant grant,
        boolean revoked
    ) { }

    private final Map<String, GrantRecord> grants =
        new ConcurrentHashMap<>();

    public AccessGrant issue(
        Identity identity,
        ManagedDevice device,
        Resource resource,
        Permission permission,
        AccessPolicy policy
    ) {
        Instant now = Instant.now();

        AccessGrant grant = new AccessGrant(
            UUID.randomUUID().toString(),
            identity.id(),
            device.id(),
            resource.id(),
            permission,
            now,
            now.plus(policy.maximumGrantDuration())
        );

        grants.put(
            grant.id(),
            new GrantRecord(grant, false)
        );

        return grant;
    }

    public boolean validate(
        String grantId,
        String identityId,
        String deviceId,
        String resourceId,
        Permission permission
    ) {
        GrantRecord record = grants.get(grantId);

        if (record == null || record.revoked()) {
            return false;
        }

        AccessGrant grant = record.grant();

        return (
            Instant.now().isBefore(grant.expiresAt()) &&
            grant.identityId().equals(identityId) &&
            grant.deviceId().equals(deviceId) &&
            grant.resourceId().equals(resourceId) &&
            grant.permission() == permission
        );
    }

    public boolean revoke(String grantId) {
        GrantRecord record = grants.get(grantId);

        if (record == null || record.revoked()) {
            return false;
        }

        grants.put(
            grantId,
            new GrantRecord(record.grant(), true)
        );

        return true;
    }

    public int revokeIdentity(String identityId) {
        int count = 0;

        for (Map.Entry<String, GrantRecord> entry :
            grants.entrySet()) {

            GrantRecord record = entry.getValue();

            if (
                record.grant().identityId().equals(identityId) &&
                !record.revoked()
            ) {
                if (
                    grants.replace(
                        entry.getKey(),
                        record,
                        new GrantRecord(record.grant(), true)
                    )
                ) {
                    count++;
                }
            }
        }

        return count;
    }
}

// ============================================================
// 12. Audit service
// ============================================================

final class AuditService {

    private final List<AuditEvent> events =
        new CopyOnWriteArrayList<>();

    public void record(AuditEvent event) {
        events.add(Objects.requireNonNull(event));
    }

    public List<AuditEvent> getEvents() {
        return List.copyOf(events);
    }

    public Map<AccessDecision, Long> aggregate() {
        return events.stream().collect(
            Collectors.groupingBy(
                AuditEvent::decision,
                Collectors.counting()
            )
        );
    }
}

// ============================================================
// 13. Policy Enforcement Point
// ============================================================

final class AccessEnforcementService {

    private final IdentityService identityService;
    private final DeviceService deviceService;
    private final ResourceService resourceService;
    private final PolicyDecisionService decisionService;
    private final GrantService grantService;
    private final AuditService auditService;

    AccessEnforcementService(
        IdentityService identityService,
        DeviceService deviceService,
        ResourceService resourceService,
        PolicyDecisionService decisionService,
        GrantService grantService,
        AuditService auditService
    ) {
        this.identityService = identityService;
        this.deviceService = deviceService;
        this.resourceService = resourceService;
        this.decisionService = decisionService;
        this.grantService = grantService;
        this.auditService = auditService;
    }

    public AccessDecisionResult requestAccess(
        String identityId,
        String deviceId,
        String resourceId,
        Permission permission,
        AccessContext context
    ) {

        Identity identity = null;
        Resource resource = null;

        AccessDecisionResult result;

        try {
            identity = identityService.authenticate(identityId);

            ManagedDevice device = deviceService.verify(
                deviceId,
                identityId
            );

            resource = resourceService.get(resourceId);

            result = decisionService.evaluate(
                identity,
                device,
                resource,
                permission,
                context
            );

            if (result.decision() == AccessDecision.ALLOW) {
                AccessPolicy policy =
                    decisionService.getPolicy(resourceId);

                grantService.issue(
                    identity,
                    device,
                    resource,
                    permission,
                    policy
                );
            }

        } catch (SecurityException | PolicyException exception) {
            result = new AccessDecisionResult(
                AccessDecision.DENY,
                exception.getMessage(),
                0,
                "",
                Instant.now()
            );
        }

        auditService.record(
            new AuditEvent(
                Instant.now(),
                identityId,
                deviceId,
                resourceId,
                permission,
                result.decision(),
                result.reason(),
                result.riskScore()
            )
        );

        return result;
    }
}

// ============================================================
// 14. Application and executable tests
// ============================================================

public class ZeroTrustArchitecture {

    private static void check(
        boolean condition,
        String message
    ) {
        if (!condition) {
            throw new AssertionError(message);
        }
    }

    public static void main(String[] args) {

        try {
            IdentityService identities = new IdentityService();
            DeviceService devices = new DeviceService();
            ResourceService resources = new ResourceService();

            GrantService grants = new GrantService();
            AuditService audit = new AuditService();

            PolicyDecisionService pdp =
                new PolicyDecisionService(
                    new ContextRiskAssessment()
                );

            Instant now = Instant.now();

            identities.register(
                new Identity(
                    "USR-001",
                    "security.analyst",
                    UserRole.SECURITY_ANALYST,
                    "security",
                    AuthenticationLevel.PHISHING_RESISTANT,
                    true,
                    true
                )
            );

            identities.register(
                new Identity(
                    "USR-002",
                    "operations.employee",
                    UserRole.EMPLOYEE,
                    "operations",
                    AuthenticationLevel.MFA,
                    true,
                    true
                )
            );

            devices.register(
                new ManagedDevice(
                    "DEV-001",
                    "USR-001",
                    true,
                    DeviceStatus.COMPLIANT,
                    now
                )
            );

            devices.register(
                new ManagedDevice(
                    "DEV-002",
                    "USR-002",
                    true,
                    DeviceStatus.COMPLIANT,
                    now
                )
            );

            resources.register(
                new Resource(
                    "RES-001",
                    "Security Intelligence Repository",
                    "security",
                    ResourceSensitivity.RESTRICTED
                )
            );

            AccessPolicy policy = new AccessPolicy(
                "POL-001",
                "RES-001",
                EnumSet.of(
                    UserRole.SECURITY_ANALYST,
                    UserRole.ADMINISTRATOR
                ),
                EnumSet.of(
                    Permission.READ,
                    Permission.EXECUTE
                ),
                AuthenticationLevel.MFA,
                true,
                true,
                40,
                Duration.ofMinutes(15)
            );

            pdp.registerPolicy(policy);

            AccessEnforcementService pep =
                new AccessEnforcementService(
                    identities,
                    devices,
                    resources,
                    pdp,
                    grants,
                    audit
                );

            AccessContext normal = new AccessContext(
                "192.0.2.10",
                "Lucknow",
                10,
                true,
                false,
                false,
                Instant.now()
            );

            AccessDecisionResult allowed = pep.requestAccess(
                "USR-001",
                "DEV-001",
                "RES-001",
                Permission.READ,
                normal
            );

            check(
                allowed.decision() == AccessDecision.ALLOW,
                "Authorized request should be allowed"
            );

            AccessDecisionResult unauthorized = pep.requestAccess(
                "USR-002",
                "DEV-002",
                "RES-001",
                Permission.READ,
                normal
            );

            check(
                unauthorized.decision() == AccessDecision.DENY,
                "Unauthorized role must be denied"
            );

            AccessDecisionResult wrongAction = pep.requestAccess(
                "USR-001",
                "DEV-001",
                "RES-001",
                Permission.DELETE,
                normal
            );

            check(
                wrongAction.decision() == AccessDecision.DENY,
                "Unauthorized action must be denied"
            );

            AccessContext risky = new AccessContext(
                "198.51.100.10",
                "UNKNOWN",
                75,
                false,
                true,
                true,
                Instant.now()
            );

            AccessDecisionResult highRisk = pep.requestAccess(
                "USR-001",
                "DEV-001",
                "RES-001",
                Permission.READ,
                risky
            );

            check(
                highRisk.decision() == AccessDecision.DENY,
                "High-risk access must be denied"
            );

            ManagedDevice device = devices.verify(
                "DEV-001",
                "USR-001"
            );

            Resource resource = resources.get("RES-001");

            AccessGrant grant = grants.issue(
                identities.authenticate("USR-001"),
                device,
                resource,
                Permission.READ,
                policy
            );

            check(
                grants.validate(
                    grant.id(),
                    "USR-001",
                    "DEV-001",
                    "RES-001",
                    Permission.READ
                ),
                "Valid grant should pass"
            );

            check(
                grants.revoke(grant.id()),
                "Grant revocation should succeed"
            );

            check(
                !grants.validate(
                    grant.id(),
                    "USR-001",
                    "DEV-001",
                    "RES-001",
                    Permission.READ
                ),
                "Revoked grant must fail"
            );

            devices.revoke("DEV-001");

            AccessDecisionResult revokedDevice = pep.requestAccess(
                "USR-001",
                "DEV-001",
                "RES-001",
                Permission.READ,
                normal
            );

            check(
                revokedDevice.decision() == AccessDecision.DENY,
                "Revoked device must be denied"
            );

            System.out.println("ZERO TRUST AUDIT REPORT");

            audit.getEvents().forEach(event ->
                System.out.println(
                    event.identityId() + " | " +
                    event.resourceId() + " | " +
                    event.permission() + " | " +
                    event.decision() + " | " +
                    event.reason()
                )
            );

            System.out.println("\nDECISION AGGREGATION");

            audit.aggregate().forEach(
                (decision, count) ->
                    System.out.println(decision + ": " + count)
            );

            System.out.println(
                "\nAll Java 17 security tests passed."
            );

        } catch (Exception exception) {
            System.err.println(
                "Security execution failed: " +
                exception.getMessage()
            );

            System.exit(1);
        }
    }
}
