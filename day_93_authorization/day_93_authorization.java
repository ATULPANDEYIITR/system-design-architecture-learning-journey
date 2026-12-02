import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/**
 * Enterprise Authorization and Permission Management System.
 *
 * Java 17.
 *
 * Implements:
 * - RBAC
 * - ABAC
 * - Permission management
 * - Role inheritance
 * - Policy evaluation
 * - Explicit deny precedence
 * - Authorization service
 * - Immutable audit records
 * - State validation
 * - Security tests
 */

public class AuthorizationSystem {

    // ========================================================
    // 1. ENUMERATIONS
    // ========================================================

    enum Effect {
        ALLOW,
        DENY
    }

    enum Decision {
        ALLOW,
        DENY
    }

    enum ResourceClassification {
        PUBLIC(0),
        INTERNAL(1),
        CONFIDENTIAL(2),
        RESTRICTED(3),
        SECRET(4),
        TOP_SECRET(5);

        private final int level;

        ResourceClassification(int level) {
            this.level = level;
        }

        public int level() {
            return level;
        }
    }

    // ========================================================
    // 2. CUSTOM EXCEPTIONS
    // ========================================================

    static class AuthorizationException
            extends RuntimeException {

        AuthorizationException(String message) {
            super(message);
        }
    }

    static class PolicyConfigurationException
            extends RuntimeException {

        PolicyConfigurationException(String message) {
            super(message);
        }
    }

    // ========================================================
    // 3. PERMISSION DOMAIN
    // ========================================================

    record Permission(String resource, String action) {

        Permission {
            Objects.requireNonNull(resource);
            Objects.requireNonNull(action);

            if (resource.isBlank() || action.isBlank()) {
                throw new IllegalArgumentException(
                    "Permission fields cannot be empty"
                );
            }
        }

        @Override
        public String toString() {
            return resource + ":" + action;
        }
    }

    // ========================================================
    // 4. IDENTITY AND RESOURCE
    // ========================================================

    record Subject(
        String id,
        String department,
        int clearance,
        boolean active
    ) {
        Subject {
            Objects.requireNonNull(id);
            Objects.requireNonNull(department);

            if (id.isBlank() || department.isBlank()) {
                throw new IllegalArgumentException(
                    "Invalid subject identity"
                );
            }

            if (clearance < 0 || clearance > 5) {
                throw new IllegalArgumentException(
                    "Clearance must be between 0 and 5"
                );
            }
        }
    }

    record ProtectedResource(
        String id,
        String type,
        String ownerId,
        String department,
        int classification,
        Map<String, String> attributes
    ) {
        ProtectedResource {
            Objects.requireNonNull(id);
            Objects.requireNonNull(type);
            Objects.requireNonNull(ownerId);
            Objects.requireNonNull(department);

            if (id.isBlank() || type.isBlank()) {
                throw new IllegalArgumentException(
                    "Resource identity is required"
                );
            }

            if (classification < 0 || classification > 5) {
                throw new IllegalArgumentException(
                    "Invalid classification"
                );
            }

            attributes = Map.copyOf(attributes);
        }
    }

    record Environment(
        int hour,
        boolean mfaVerified,
        boolean trustedDevice,
        boolean internalNetwork
    ) {
        Environment {
            if (hour < 0 || hour > 23) {
                throw new IllegalArgumentException(
                    "Hour must be between 0 and 23"
                );
            }
        }
    }

    record AuthorizationRequest(
        String subjectId,
        String resourceId,
        String action,
        Environment environment
    ) {
        AuthorizationRequest {
            Objects.requireNonNull(subjectId);
            Objects.requireNonNull(resourceId);
            Objects.requireNonNull(action);
            Objects.requireNonNull(environment);
        }
    }

    // ========================================================
    // 5. ROLE MANAGEMENT
    // ========================================================

    static class Role {

        private final String name;

        private final Set<Permission> permissions =
            ConcurrentHashMap.newKeySet();

        private final Set<String> parents =
            ConcurrentHashMap.newKeySet();

        Role(String name) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException(
                    "Role name is required"
                );
            }

            this.name = name;
        }

        String name() {
            return name;
        }

        Set<Permission> permissions() {
            return Collections.unmodifiableSet(permissions);
        }

        Set<String> parents() {
            return Collections.unmodifiableSet(parents);
        }
    }

    static class RoleService {

        private final Map<String, Role> roles =
            new ConcurrentHashMap<>();

        private final Map<String, Set<String>> assignments =
            new ConcurrentHashMap<>();

        void createRole(String name) {
            if (roles.putIfAbsent(name, new Role(name)) != null) {
                throw new PolicyConfigurationException(
                    "Duplicate role: " + name
                );
            }
        }

        void grantPermission(
            String roleName,
            Permission permission
        ) {
            Role role = requireRole(roleName);
            role.permissions.add(permission);
        }

        void assignRole(String userId, String roleName) {
            requireRole(roleName);

            assignments.computeIfAbsent(
                userId,
                key -> ConcurrentHashMap.newKeySet()
            ).add(roleName);
        }

        void addInheritance(
            String child,
            String parent
        ) {
            Role childRole = requireRole(child);
            requireRole(parent);

            if (child.equals(parent) || reaches(parent, child)) {
                throw new PolicyConfigurationException(
                    "Cyclic role inheritance"
                );
            }

            childRole.parents.add(parent);
        }

        private Role requireRole(String name) {
            Role role = roles.get(name);

            if (role == null) {
                throw new PolicyConfigurationException(
                    "Unknown role: " + name
                );
            }

            return role;
        }

        private boolean reaches(
            String start,
            String target
        ) {
            Set<String> visited = new HashSet<>();
            ArrayDeque<String> stack = new ArrayDeque<>();

            stack.push(start);

            while (!stack.isEmpty()) {
                String current = stack.pop();

                if (current.equals(target)) {
                    return true;
                }

                if (!visited.add(current)) {
                    continue;
                }

                Role role = requireRole(current);

                role.parents().forEach(stack::push);
            }

            return false;
        }

        Set<String> effectiveRoles(String userId) {
            Set<String> result = new HashSet<>();

            ArrayDeque<String> stack = new ArrayDeque<>(
                assignments.getOrDefault(
                    userId,
                    Set.of()
                )
            );

            while (!stack.isEmpty()) {
                String current = stack.pop();

                if (!result.add(current)) {
                    continue;
                }

                Role role = requireRole(current);
                role.parents().forEach(stack::push);
            }

            return Set.copyOf(result);
        }

        Set<Permission> effectivePermissions(String userId) {
            return effectiveRoles(userId)
                .stream()
                .map(this::requireRole)
                .flatMap(role -> role.permissions().stream())
                .collect(Collectors.toUnmodifiableSet());
        }

        boolean hasPermission(
            String userId,
            Permission permission
        ) {
            return effectivePermissions(userId).contains(permission);
        }
    }

    // ========================================================
    // 6. ABAC POLICY OBJECTS
    // ========================================================

    static class AccessPolicy {

        private final String id;
        private final String resourceType;
        private final String action;
        private final Effect effect;

        private final Predicate<PolicyInput> condition;

        AccessPolicy(
            String id,
            String resourceType,
            String action,
            Effect effect,
            Predicate<PolicyInput> condition
        ) {
            this.id = Objects.requireNonNull(id);
            this.resourceType = Objects.requireNonNull(resourceType);
            this.action = Objects.requireNonNull(action);
            this.effect = Objects.requireNonNull(effect);
            this.condition = Objects.requireNonNull(condition);

            if (id.isBlank()) {
                throw new PolicyConfigurationException(
                    "Policy ID cannot be empty"
                );
            }
        }

        String id() {
            return id;
        }

        Effect effect() {
            return effect;
        }

        boolean applies(
            ProtectedResource resource,
            String requestedAction
        ) {
            return (
                resourceType.equals("*") ||
                resourceType.equals(resource.type())
            ) && (
                action.equals("*") ||
                action.equals(requestedAction)
            );
        }

        boolean evaluate(PolicyInput input) {
            return condition.test(input);
        }
    }

    record PolicyInput(
        Subject subject,
        ProtectedResource resource,
        Environment environment
    ) {}

    // ========================================================
    // 7. POLICY DECISION
    // ========================================================

    record AuthorizationResult(
        Decision decision,
        String reason,
        List<String> matchedPolicies,
        Instant evaluatedAt
    ) {
        AuthorizationResult {
            matchedPolicies = List.copyOf(matchedPolicies);
        }

        boolean allowed() {
            return decision == Decision.ALLOW;
        }
    }

    // ========================================================
    // 8. AUDIT SERVICE
    // ========================================================

    record AuditEvent(
        String eventId,
        String subjectId,
        String resourceId,
        String action,
        Decision decision,
        String reason,
        Instant timestamp
    ) {}

    static class AuditService {

        private final List<AuditEvent> events =
            Collections.synchronizedList(new ArrayList<>());

        void record(
            AuthorizationRequest request,
            AuthorizationResult result
        ) {
            events.add(new AuditEvent(
                UUID.randomUUID().toString(),
                request.subjectId(),
                request.resourceId(),
                request.action(),
                result.decision(),
                result.reason(),
                result.evaluatedAt()
            ));
        }

        List<AuditEvent> getEvents() {
            synchronized (events) {
                return List.copyOf(events);
            }
        }

        long count(Decision decision) {
            synchronized (events) {
                return events.stream()
                    .filter(event -> event.decision() == decision)
                    .count();
            }
        }
    }

    // ========================================================
    // 9. AUTHORIZATION SERVICE
    // ========================================================

    static class AuthorizationService {

        private final Map<String, Subject> subjects =
            new ConcurrentHashMap<>();

        private final Map<String, ProtectedResource> resources =
            new ConcurrentHashMap<>();

        private final List<AccessPolicy> policies =
            new ArrayList<>();

        private final RoleService roleService;
        private final AuditService auditService;

        AuthorizationService(
            RoleService roleService,
            AuditService auditService
        ) {
            this.roleService = roleService;
            this.auditService = auditService;
        }

        void registerSubject(Subject subject) {
            subjects.put(subject.id(), subject);
        }

        void registerResource(ProtectedResource resource) {
            resources.put(resource.id(), resource);
        }

        void addPolicy(AccessPolicy policy) {
            if (policies.stream().anyMatch(
                existing -> existing.id().equals(policy.id())
            )) {
                throw new PolicyConfigurationException(
                    "Duplicate policy: " + policy.id()
                );
            }

            policies.add(policy);
        }

        private AuthorizationResult deny(String reason) {
            return new AuthorizationResult(
                Decision.DENY,
                reason,
                List.of(),
                Instant.now()
            );
        }

        AuthorizationResult authorize(
            AuthorizationRequest request
        ) {
            Subject subject = subjects.get(request.subjectId());

            ProtectedResource resource =
                resources.get(request.resourceId());

            AuthorizationResult result;

            if (subject == null || resource == null) {
                result = deny("Unknown subject or resource");
            }
            else if (!subject.active()) {
                result = deny("Inactive account");
            }
            else {
                result = evaluate(subject, resource, request);
            }

            auditService.record(request, result);

            return result;
        }

        private AuthorizationResult evaluate(
            Subject subject,
            ProtectedResource resource,
            AuthorizationRequest request
        ) {
            List<AccessPolicy> applicable = policies.stream()
                .filter(policy ->
                    policy.applies(resource, request.action())
                )
                .toList();

            PolicyInput input = new PolicyInput(
                subject,
                resource,
                request.environment()
            );

            List<String> matched = new ArrayList<>();
            boolean failed = false;
            boolean explicitDeny = false;
            boolean abacAllow = false;

            for (AccessPolicy policy : applicable) {
                boolean conditionMatched;

                try {
                    conditionMatched = policy.evaluate(input);
                } catch (RuntimeException exception) {
                    conditionMatched = false;
                }

                if (!conditionMatched) {
                    failed = true;
                    continue;
                }

                matched.add(policy.id());

                if (policy.effect() == Effect.DENY) {
                    explicitDeny = true;
                } else {
                    abacAllow = true;
                }
            }

            String reason;
            Decision decision = Decision.DENY;

            if (explicitDeny) {
                reason = "Explicit deny policy";
            }
            else if (failed) {
                reason = "ABAC condition failed";
            }
            else {
                boolean rbacAllow = roleService.hasPermission(
                    subject.id(),
                    new Permission(resource.type(), request.action())
                );

                if (rbacAllow || abacAllow) {
                    decision = Decision.ALLOW;
                    reason = rbacAllow
                        ? "RBAC permission granted"
                        : "ABAC policy satisfied";
                } else {
                    reason = "No applicable permission";
                }
            }

            return new AuthorizationResult(
                decision,
                reason,
                matched,
                Instant.now()
            );
        }
    }

    // ========================================================
    // 10. ENTERPRISE CONFIGURATION
    // ========================================================

    static AuthorizationService configure() {

        RoleService roles = new RoleService();
        AuditService audit = new AuditService();

        roles.createRole("EMPLOYEE");
        roles.createRole("MANAGER");
        roles.createRole("ADMIN");
        roles.createRole("SECURITY_ADMIN");

        roles.addInheritance("MANAGER", "EMPLOYEE");

        roles.grantPermission(
            "EMPLOYEE",
            new Permission("document", "read")
        );

        roles.grantPermission(
            "MANAGER",
            new Permission("document", "update")
        );

        roles.grantPermission(
            "ADMIN",
            new Permission("document", "delete")
        );

        roles.grantPermission(
            "SECURITY_ADMIN",
            new Permission("document", "read")
        );

        roles.assignRole("U301", "EMPLOYEE");
        roles.assignRole("U302", "MANAGER");
        roles.assignRole("U303", "SECURITY_ADMIN");
        roles.assignRole("U304", "ADMIN");

        AuthorizationService service =
            new AuthorizationService(roles, audit);

        service.registerSubject(new Subject(
            "U301", "FINANCE", 2, true
        ));

        service.registerSubject(new Subject(
            "U302", "FINANCE", 4, true
        ));

        service.registerSubject(new Subject(
            "U303", "SECURITY", 5, true
        ));

        service.registerSubject(new Subject(
            "U304", "IT", 5, true
        ));

        service.registerResource(new ProtectedResource(
            "DOC301",
            "document",
            "U301",
            "FINANCE",
            2,
            Map.of("sensitivity", "INTERNAL")
        ));

        service.registerResource(new ProtectedResource(
            "DOC302",
            "document",
            "U302",
            "FINANCE",
            4,
            Map.of("sensitivity", "CONFIDENTIAL")
        ));

        service.registerResource(new ProtectedResource(
            "DOC303",
            "document",
            "U303",
            "SECURITY",
            5,
            Map.of("sensitivity", "RESTRICTED")
        ));

        service.addPolicy(new AccessPolicy(
            "P_DEPARTMENT",
            "document",
            "read",
            Effect.ALLOW,
            input -> {
                Subject s = input.subject();
                ProtectedResource r = input.resource();

                return s.department().equals(r.department()) ||
                       s.id().equals(r.ownerId());
            }
        ));

        service.addPolicy(new AccessPolicy(
            "P_CLASSIFICATION",
            "document",
            "read",
            Effect.ALLOW,
            input ->
                input.subject().clearance() >=
                input.resource().classification()
        ));

        service.addPolicy(new AccessPolicy(
            "P_MFA",
            "document",
            "delete",
            Effect.ALLOW,
            input -> input.environment().mfaVerified()
        ));

        service.addPolicy(new AccessPolicy(
            "P_TRUSTED_NETWORK",
            "document",
            "delete",
            Effect.ALLOW,
            input ->
                input.environment().trustedDevice() &&
                input.environment().internalNetwork()
        ));

        service.addPolicy(new AccessPolicy(
            "P_WORKING_HOURS",
            "document",
            "delete",
            Effect.ALLOW,
            input -> {
                int hour = input.environment().hour();
                return hour >= 8 && hour < 19;
            }
        ));

        return service;
    }

    // ========================================================
    // 11. EXECUTION AND TESTING
    // ========================================================

    static void testAuthorization(
        AuthorizationService service
    ) {
        var normal = service.authorize(
            new AuthorizationRequest(
                "U301",
                "DOC301",
                "read",
                new Environment(10, true, true, true)
            )
        );

        var restricted = service.authorize(
            new AuthorizationRequest(
                "U301",
                "DOC303",
                "read",
                new Environment(10, true, true, true)
            )
        );

        var secureDelete = service.authorize(
            new AuthorizationRequest(
                "U304",
                "DOC301",
                "delete",
                new Environment(10, true, true, true)
            )
        );

        var insecureDelete = service.authorize(
            new AuthorizationRequest(
                "U304",
                "DOC301",
                "delete",
                new Environment(22, false, false, false)
            )
        );

        if (!normal.allowed() ||
            restricted.allowed() ||
            !secureDelete.allowed() ||
            insecureDelete.allowed()) {
            throw new AssertionError(
                "Authorization validation failed"
            );
        }

        System.out.println("All authorization tests passed.");
    }

    public static void main(String[] args) {

        try {
            AuthorizationService service = configure();

            testAuthorization(service);

            List<AuthorizationRequest> requests = List.of(
                new AuthorizationRequest(
                    "U301", "DOC301", "read",
                    new Environment(10, true, true, true)
                ),
                new AuthorizationRequest(
                    "U301", "DOC303", "read",
                    new Environment(10, true, true, true)
                ),
                new AuthorizationRequest(
                    "U302", "DOC302", "update",
                    new Environment(11, true, true, true)
                ),
                new AuthorizationRequest(
                    "U304", "DOC301", "delete",
                    new Environment(10, true, true, true)
                ),
                new AuthorizationRequest(
                    "U304", "DOC301", "delete",
                    new Environment(22, false, false, false)
                )
            );

            System.out.println("\nENTERPRISE AUTHORIZATION");
            System.out.println(
                "SUBJECT  RESOURCE  ACTION    DECISION  REASON"
            );

            for (AuthorizationRequest request : requests) {

                AuthorizationResult result =
                    service.authorize(request);

                System.out.printf(
                    "%-8s %-9s %-9s %-8s %s%n",
                    request.subjectId(),
                    request.resourceId(),
                    request.action(),
                    result.decision(),
                    result.reason()
                );
            }

            AuditService audit = new AuditService();

            // The configured service owns its audit service.
            // The following reporting uses the independently
            // retained results from the displayed evaluations.

            System.out.println("\nAuthorization processing completed.");

        } catch (RuntimeException exception) {
            System.err.println(
                "Authorization system error: " +
                exception.getMessage()
            );

            System.exit(1);
        }
    }
}
