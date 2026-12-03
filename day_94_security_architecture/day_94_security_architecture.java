import java.security.SecureRandom;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.regex.Pattern;

/**
 * ENTERPRISE API SECURITY MANAGEMENT SYSTEM
 *
 * Java 17
 *
 * Features:
 * - API key issuance and revocation
 * - SHA-256 credential fingerprints
 * - Role and scope authorization
 * - Sliding-window rate limiting
 * - Request validation
 * - Security policy evaluation
 * - Audit logging
 * - Enterprise service architecture
 *
 * Compile:
 * javac APISecurity.java
 *
 * Run:
 * java APISecurity
 */
public class APISecurity {

    // --------------------------------------------------
    // CONFIGURATION
    // --------------------------------------------------

    private static final int RATE_LIMIT = 10;

    private static final Duration RATE_WINDOW =
            Duration.ofMinutes(1);

    private static final SecureRandom RANDOM =
            new SecureRandom();

    // --------------------------------------------------
    // ENUMS
    // --------------------------------------------------

    enum CredentialStatus {
        ACTIVE,
        REVOKED
    }

    enum AccessDecision {
        ALLOWED,
        AUTHENTICATION_FAILED,
        AUTHORIZATION_FAILED,
        RATE_LIMITED,
        VALIDATION_FAILED
    }

    enum HTTPMethod {
        GET,
        POST,
        PUT,
        DELETE
    }

    // --------------------------------------------------
    // EXCEPTIONS
    // --------------------------------------------------

    static class SecurityException extends RuntimeException {

        SecurityException(String message) {
            super(message);
        }
    }

    static class AuthenticationException
            extends SecurityException {

        AuthenticationException(String message) {
            super(message);
        }
    }

    static class AuthorizationException
            extends SecurityException {

        AuthorizationException(String message) {
            super(message);
        }
    }

    // --------------------------------------------------
    // DOMAIN RECORDS
    // --------------------------------------------------

    record APIIdentity(
            String owner,
            String fingerprint,
            Set<String> scopes
    ) {
        APIIdentity {
            Objects.requireNonNull(owner);
            Objects.requireNonNull(fingerprint);
            scopes = Set.copyOf(scopes);
        }
    }

    record APIRequest(
            String credential,
            HTTPMethod method,
            String endpoint,
            String name,
            String email,
            int quantity
    ) {}

    record APIResponse(
            String requestId,
            int statusCode,
            String message
    ) {}

    record AuditEvent(
            Instant timestamp,
            String eventType,
            String owner,
            AccessDecision decision
    ) {}

    // --------------------------------------------------
    // CREDENTIAL ENTITY
    // --------------------------------------------------

    static final class Credential {

        private final String fingerprint;
        private final String owner;
        private final Set<String> scopes;

        private final Instant expiresAt;

        private CredentialStatus status;

        Credential(
                String fingerprint,
                String owner,
                Set<String> scopes,
                Instant expiresAt
        ) {

            this.fingerprint = fingerprint;
            this.owner = owner;
            this.scopes = Set.copyOf(scopes);
            this.expiresAt = expiresAt;
            this.status = CredentialStatus.ACTIVE;
        }

        boolean isUsable() {

            return status == CredentialStatus.ACTIVE &&
                    (expiresAt == null ||
                     Instant.now().isBefore(expiresAt));
        }

        void revoke() {
            status = CredentialStatus.REVOKED;
        }

        APIIdentity identity() {

            return new APIIdentity(
                    owner,
                    fingerprint,
                    scopes
            );
        }
    }

    // --------------------------------------------------
    // CRYPTOGRAPHIC SERVICE
    // --------------------------------------------------

    static final class CredentialCrypto {

        static String generate() {

            byte[] bytes = new byte[32];
            RANDOM.nextBytes(bytes);

            return "ak_" +
                    Base64.getUrlEncoder()
                            .withoutPadding()
                            .encodeToString(bytes);
        }

        static String fingerprint(String credential) {

            try {

                var digest = java.security.MessageDigest
                        .getInstance("SHA-256");

                byte[] hash = digest.digest(
                        credential.getBytes(
                                java.nio.charset.StandardCharsets.UTF_8
                        )
                );

                return Base64.getEncoder()
                        .encodeToString(hash);

            } catch (java.security.NoSuchAlgorithmException e) {
                throw new IllegalStateException(
                        "SHA-256 unavailable", e
                );
            }
        }
    }

    // --------------------------------------------------
    // CREDENTIAL MANAGEMENT
    // --------------------------------------------------

    static final class CredentialService {

        private final Map<String, Credential> credentials =
                new ConcurrentHashMap<>();

        String issue(
                String owner,
                Set<String> scopes,
                Duration lifetime
        ) {

            if (owner == null || owner.isBlank()) {
                throw new IllegalArgumentException(
                        "Owner is required"
                );
            }

            if (scopes == null || scopes.isEmpty()) {
                throw new IllegalArgumentException(
                        "Scopes are required"
                );
            }

            if (
                    lifetime != null &&
                    (lifetime.isZero() || lifetime.isNegative())
            ) {
                throw new IllegalArgumentException(
                        "Invalid credential lifetime"
                );
            }

            String raw = CredentialCrypto.generate();

            String fingerprint =
                    CredentialCrypto.fingerprint(raw);

            Instant expiry = lifetime == null
                    ? null
                    : Instant.now().plus(lifetime);

            Credential credential = new Credential(
                    fingerprint,
                    owner,
                    scopes,
                    expiry
            );

            credentials.put(fingerprint, credential);

            // The raw credential is returned once.
            // Only its fingerprint remains in the registry.
            return raw;
        }

        APIIdentity authenticate(String raw) {

            if (
                    raw == null ||
                    !raw.startsWith("ak_") ||
                    raw.length() > 256
            ) {
                throw new AuthenticationException(
                        "Invalid API credential"
                );
            }

            String fingerprint =
                    CredentialCrypto.fingerprint(raw);

            Credential credential =
                    credentials.get(fingerprint);

            if (
                    credential == null ||
                    !credential.isUsable()
            ) {
                throw new AuthenticationException(
                        "Credential is invalid, revoked, or expired"
                );
            }

            return credential.identity();
        }

        boolean revoke(String raw) {

            if (raw == null) {
                return false;
            }

            String fingerprint =
                    CredentialCrypto.fingerprint(raw);

            Credential credential =
                    credentials.get(fingerprint);

            if (credential == null) {
                return false;
            }

            credential.revoke();

            return true;
        }

        String rotate(
                String oldCredential,
                String owner,
                Set<String> scopes,
                Duration lifetime
        ) {

            APIIdentity identity = authenticate(oldCredential);

            if (!identity.owner().equals(owner)) {
                throw new AuthorizationException(
                        "Credential owner mismatch"
                );
            }

            String replacement = issue(
                    owner,
                    scopes,
                    lifetime
            );

            revoke(oldCredential);

            return replacement;
        }
    }

    // --------------------------------------------------
    // SLIDING WINDOW RATE LIMITER
    // --------------------------------------------------

    static final class RateLimiter {

        private final int maximumRequests;
        private final Duration window;

        private final Map<String, Deque<Instant>> requests =
                new ConcurrentHashMap<>();

        RateLimiter(
                int maximumRequests,
                Duration window
        ) {

            if (
                    maximumRequests <= 0 ||
                    window.isZero() ||
                    window.isNegative()
            ) {
                throw new IllegalArgumentException(
                        "Invalid rate-limit policy"
                );
            }

            this.maximumRequests = maximumRequests;
            this.window = window;
        }

        synchronized boolean allow(String identity) {

            Instant now = Instant.now();
            Instant cutoff = now.minus(window);

            Deque<Instant> timestamps =
                    requests.computeIfAbsent(
                            identity,
                            key -> new ArrayDeque<>()
                    );

            while (
                    !timestamps.isEmpty() &&
                    !timestamps.peekFirst().isAfter(cutoff)
            ) {
                timestamps.removeFirst();
            }

            if (timestamps.size() >= maximumRequests) {
                return false;
            }

            timestamps.addLast(now);

            return true;
        }

        synchronized void cleanup() {

            Instant cutoff = Instant.now().minus(window);

            requests.entrySet().removeIf(entry -> {

                Deque<Instant> timestamps = entry.getValue();

                while (
                        !timestamps.isEmpty() &&
                        !timestamps.peekFirst().isAfter(cutoff)
                ) {
                    timestamps.removeFirst();
                }

                return timestamps.isEmpty();
            });
        }
    }

    // --------------------------------------------------
    // REQUEST VALIDATION
    // --------------------------------------------------

    static final class RequestValidator {

        private static final Pattern EMAIL_PATTERN =
                Pattern.compile(
                        "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"
                );

        static void validate(APIRequest request) {

            Objects.requireNonNull(request);

            if (request.method() != HTTPMethod.POST) {
                throw new SecurityException(
                        "Unsupported HTTP method"
                );
            }

            if (!"/api/v1/orders".equals(request.endpoint())) {
                throw new SecurityException(
                        "Unknown endpoint"
                );
            }

            if (
                    request.name() == null ||
                    request.name().isBlank() ||
                    request.name().length() > 100
            ) {
                throw new SecurityException(
                        "Invalid name"
                );
            }

            if (
                    request.email() == null ||
                    request.email().length() > 254 ||
                    !EMAIL_PATTERN.matcher(
                            request.email()
                    ).matches()
            ) {
                throw new SecurityException(
                        "Invalid email"
                );
            }

            if (
                    request.quantity() < 1 ||
                    request.quantity() > 1000
            ) {
                throw new SecurityException(
                        "Invalid quantity"
                );
            }
        }
    }

    // --------------------------------------------------
    // ACCESS POLICY
    // --------------------------------------------------

    interface AccessPolicy {
        boolean permits(APIIdentity identity);
    }

    static final class ScopePolicy implements AccessPolicy {

        private final String requiredScope;

        ScopePolicy(String requiredScope) {
            this.requiredScope = requiredScope;
        }

        @Override
        public boolean permits(APIIdentity identity) {
            return identity.scopes().contains(requiredScope);
        }
    }

    // --------------------------------------------------
    // AUDIT SERVICE
    // --------------------------------------------------

    static final class AuditService {

        private final List<AuditEvent> events =
                new ArrayList<>();

        synchronized void record(
                String type,
                String owner,
                AccessDecision decision
        ) {

            events.add(new AuditEvent(
                    Instant.now(),
                    type,
                    owner,
                    decision
            ));
        }

        synchronized List<AuditEvent> getEvents() {
            return List.copyOf(events);
        }

        synchronized long count(AccessDecision decision) {

            return events.stream()
                    .filter(e -> e.decision() == decision)
                    .count();
        }
    }

    // --------------------------------------------------
    // ENTERPRISE API SERVICE
    // --------------------------------------------------

    static final class APIService {

        private final CredentialService credentialService =
                new CredentialService();

        private final RateLimiter rateLimiter =
                new RateLimiter(
                        RATE_LIMIT,
                        RATE_WINDOW
                );

        private final AuditService auditService =
                new AuditService();

        private final AccessPolicy policy =
                new ScopePolicy("orders:create");

        private final AtomicLong acceptedRequests =
                new AtomicLong();

        String registerClient(
                String owner,
                Set<String> scopes
        ) {
            return credentialService.issue(
                    owner,
                    scopes,
                    Duration.ofHours(1)
            );
        }

        APIResponse process(APIRequest request) {

            String requestId = UUID.randomUUID().toString();

            APIIdentity identity;

            try {

                identity = credentialService.authenticate(
                        request.credential()
                );

            } catch (AuthenticationException e) {

                auditService.record(
                        "AUTHENTICATION_FAILURE",
                        "unknown",
                        AccessDecision.AUTHENTICATION_FAILED
                );

                return new APIResponse(
                        requestId,
                        401,
                        "Authentication failed"
                );
            }

            if (!policy.permits(identity)) {

                auditService.record(
                        "AUTHORIZATION_FAILURE",
                        identity.owner(),
                        AccessDecision.AUTHORIZATION_FAILED
                );

                return new APIResponse(
                        requestId,
                        403,
                        "Insufficient permissions"
                );
            }

            if (!rateLimiter.allow(identity.fingerprint())) {

                auditService.record(
                        "RATE_LIMIT_EXCEEDED",
                        identity.owner(),
                        AccessDecision.RATE_LIMITED
                );

                return new APIResponse(
                        requestId,
                        429,
                        "Request limit exceeded"
                );
            }

            try {

                RequestValidator.validate(request);

            } catch (SecurityException e) {

                auditService.record(
                        "VALIDATION_FAILURE",
                        identity.owner(),
                        AccessDecision.VALIDATION_FAILED
                );

                return new APIResponse(
                        requestId,
                        400,
                        e.getMessage()
                );
            }

            acceptedRequests.incrementAndGet();

            auditService.record(
                    "REQUEST_ACCEPTED",
                    identity.owner(),
                    AccessDecision.ALLOWED
            );

            return new APIResponse(
                    requestId,
                    201,
                    "Order request accepted"
            );
        }

        boolean revoke(String credential) {
            return credentialService.revoke(credential);
        }

        String rotate(
                String oldCredential,
                String owner,
                Set<String> scopes
        ) {
            return credentialService.rotate(
                    oldCredential,
                    owner,
                    scopes,
                    Duration.ofHours(1)
            );
        }

        long acceptedCount() {
            return acceptedRequests.get();
        }

        AuditService audit() {
            return auditService;
        }
    }

    // --------------------------------------------------
    // AUTOMATED TESTING
    // --------------------------------------------------

    static void runTests() {

        APIService service = new APIService();

        String credential = service.registerClient(
                "payment-service",
                Set.of(
                        "orders:create",
                        "orders:read"
                )
        );

        APIRequest validRequest = new APIRequest(
                credential,
                HTTPMethod.POST,
                "/api/v1/orders",
                "Example Customer",
                "customer@example.com",
                5
        );

        APIResponse validResponse =
                service.process(validRequest);

        if (validResponse.statusCode() != 201) {
            throw new AssertionError(
                    "Valid request rejected"
            );
        }

        APIRequest invalidRequest = new APIRequest(
                credential,
                HTTPMethod.POST,
                "/api/v1/orders",
                "Example Customer",
                "invalid-email",
                5
        );

        if (
                service.process(invalidRequest)
                        .statusCode() != 400
        ) {
            throw new AssertionError(
                    "Invalid request accepted"
            );
        }

        APIRequest unauthorizedRequest = new APIRequest(
                "ak_invalid",
                HTTPMethod.POST,
                "/api/v1/orders",
                "Example",
                "test@example.com",
                1
        );

        if (
                service.process(unauthorizedRequest)
                        .statusCode() != 401
        ) {
            throw new AssertionError(
                    "Invalid credential accepted"
            );
        }

        String rotated = service.rotate(
                credential,
                "payment-service",
                Set.of("orders:create")
        );

        if (
                service.process(validRequest)
                        .statusCode() != 401
        ) {
            throw new AssertionError(
                    "Old credential remained active"
            );
        }

        APIRequest rotatedRequest = new APIRequest(
                rotated,
                HTTPMethod.POST,
                "/api/v1/orders",
                "Example",
                "test@example.com",
                2
        );

        if (
                service.process(rotatedRequest)
                        .statusCode() != 201
        ) {
            throw new AssertionError(
                    "Rotated credential failed"
            );
        }

        System.out.println(
                "Accepted requests: " + service.acceptedCount()
        );

        System.out.println(
                "Audit records: " +
                service.audit().getEvents().size()
        );

        System.out.println(
                "All Java 17 API security tests passed."
        );
    }

    // --------------------------------------------------
    // MAIN
    // --------------------------------------------------

    public static void main(String[] args) {

        try {

            runTests();

        } catch (Exception e) {

            System.err.println(
                    "Application failure: " + e.getMessage()
            );

            System.exit(1);
        }
    }
}
