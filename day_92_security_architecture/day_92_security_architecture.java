import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import javax.crypto.Mac;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Security Architecture: Enterprise Authentication and Authorization.
 *
 * Java 17 implementation.
 *
 * Features:
 * - Identity lifecycle
 * - PBKDF2 password verification
 * - Account lockout
 * - Server-side sessions
 * - Session revocation
 * - HS256 JWT signing and verification
 * - Opaque access and refresh tokens
 * - Refresh-token rotation and replay detection
 * - OAuth 2.0 PKCE transaction validation
 * - RBAC policy evaluation
 * - Enterprise audit events
 *
 * Compile: javac AuthenticationArchitecture.java
 * Run: java AuthenticationArchitecture
 */
public class AuthenticationArchitecture {

    private static final SecureRandom RANDOM = new SecureRandom();

    private static final int PBKDF2_ITERATIONS = 600_000;
    private static final int MAX_FAILED_ATTEMPTS = 5;

    enum AccountStatus {
        ACTIVE,
        LOCKED,
        DISABLED
    }

    enum TokenType {
        ACCESS,
        REFRESH
    }

    enum SessionStatus {
        ACTIVE,
        REVOKED,
        EXPIRED
    }

    enum ReviewResult {
        ALLOW,
        UNAUTHENTICATED,
        FORBIDDEN,
        EXPIRED,
        ACCOUNT_DISABLED
    }

    static class SecurityException extends RuntimeException {
        SecurityException(String message) {
            super(message);
        }
    }

    record Credentials(
        String salt,
        String passwordHash,
        int iterations
    ) {}

    record UserIdentity(
        String userId,
        String username,
        Set<String> roles,
        AccountStatus status
    ) {
        UserIdentity {
            roles = Set.copyOf(roles);
        }
    }

    record SessionSnapshot(
        String sessionId,
        String userId,
        long createdAt,
        long expiresAt,
        String csrfToken
    ) {}

    record TokenClaims(
        String subject,
        Set<String> roles,
        long issuedAt,
        long expiresAt,
        String identifier
    ) {
        TokenClaims {
            roles = Set.copyOf(roles);
        }
    }

    record OAuthResult(
        String redirectUri,
        boolean authenticated
    ) {}

    static class Account {
        private final String id;
        private final String username;
        private final Credentials credentials;
        private final Set<String> roles;

        private AccountStatus status = AccountStatus.ACTIVE;
        private final AtomicInteger failedAttempts = new AtomicInteger(0);

        Account(
            String id,
            String username,
            Credentials credentials,
            Set<String> roles
        ) {
            this.id = id;
            this.username = username;
            this.credentials = credentials;
            this.roles = Set.copyOf(roles);
        }

        UserIdentity identity() {
            return new UserIdentity(
                id,
                username,
                roles,
                status
            );
        }
    }

    static class PasswordService {

        static Credentials hash(char[] password) {
            validatePassword(password);

            byte[] salt = new byte[16];
            RANDOM.nextBytes(salt);

            PBEKeySpec specification = new PBEKeySpec(
                password,
                salt,
                PBKDF2_ITERATIONS,
                256
            );

            try {
                SecretKeyFactory factory =
                    SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");

                byte[] hash = factory.generateSecret(specification).getEncoded();

                return new Credentials(
                    Base64.getEncoder().encodeToString(salt),
                    Base64.getEncoder().encodeToString(hash),
                    PBKDF2_ITERATIONS
                );

            } catch (Exception exception) {
                throw new SecurityException("Password hashing failed");
            } finally {
                specification.clearPassword();
            }
        }

        static boolean verify(char[] password, Credentials credentials) {
            byte[] salt = Base64.getDecoder().decode(credentials.salt());

            PBEKeySpec specification = new PBEKeySpec(
                password,
                salt,
                credentials.iterations(),
                256
            );

            try {
                SecretKeyFactory factory =
                    SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");

                byte[] candidate =
                    factory.generateSecret(specification).getEncoded();

                byte[] expected = Base64.getDecoder().decode(
                    credentials.passwordHash()
                );

                return MessageDigest.isEqual(candidate, expected);

            } catch (Exception exception) {
                throw new SecurityException("Password verification failed");
            } finally {
                specification.clearPassword();
            }
        }

        private static void validatePassword(char[] password) {
            if (password == null ||
                password.length < 12 ||
                password.length > 256) {
                throw new SecurityException("Invalid password length");
            }
        }
    }

    static class SessionService {

        private static class Session {
            final String id;
            final String userId;
            final long createdAt;
            final long expiresAt;
            final String csrfToken;

            volatile SessionStatus status = SessionStatus.ACTIVE;

            Session(
                String id,
                String userId,
                long createdAt,
                long expiresAt,
                String csrfToken
            ) {
                this.id = id;
                this.userId = userId;
                this.createdAt = createdAt;
                this.expiresAt = expiresAt;
                this.csrfToken = csrfToken;
            }
        }

        private final Map<String, Session> sessions =
            new ConcurrentHashMap<>();

        SessionSnapshot create(String userId, int lifetimeSeconds) {
            if (lifetimeSeconds < 60 || lifetimeSeconds > 86400) {
                throw new SecurityException("Invalid session lifetime");
            }

            long now = System.currentTimeMillis();

            Session session = new Session(
                randomToken(32),
                userId,
                now,
                now + lifetimeSeconds * 1000L,
                randomToken(32)
            );

            sessions.put(session.id, session);

            return snapshot(session);
        }

        SessionSnapshot validate(
            String sessionId,
            String csrfToken,
            boolean requireCsrf
        ) {
            Session session = sessions.get(sessionId);

            if (session == null || session.status != SessionStatus.ACTIVE) {
                throw new SecurityException("Invalid session");
            }

            if (session.expiresAt <= System.currentTimeMillis()) {
                session.status = SessionStatus.EXPIRED;
                throw new SecurityException("Session expired");
            }

            if (requireCsrf &&
                (csrfToken == null ||
                 !constantTimeEquals(session.csrfToken, csrfToken))) {
                throw new SecurityException("CSRF validation failed");
            }

            return snapshot(session);
        }

        void revoke(String sessionId) {
            Session session = sessions.get(sessionId);

            if (session != null) {
                session.status = SessionStatus.REVOKED;
            }
        }

        void revokeUser(String userId) {
            sessions.values().stream()
                .filter(session -> session.userId.equals(userId))
                .forEach(session -> session.status = SessionStatus.REVOKED);
        }

        private SessionSnapshot snapshot(Session session) {
            return new SessionSnapshot(
                session.id,
                session.userId,
                session.createdAt,
                session.expiresAt,
                session.csrfToken
            );
        }
    }

    static class JWTService {

        private final byte[] secret;
        private final Set<String> revokedIdentifiers =
            ConcurrentHashMap.newKeySet();

        JWTService(byte[] secret) {
            if (secret == null || secret.length < 32) {
                throw new SecurityException("JWT key must contain 32 bytes");
            }

            this.secret = secret.clone();
        }

        String sign(UserIdentity identity, int lifetimeSeconds) {
            if (lifetimeSeconds <= 0 || lifetimeSeconds > 3600) {
                throw new SecurityException("Invalid JWT lifetime");
            }

            long now = System.currentTimeMillis() / 1000;

            String identifier = randomToken(16);

            String header = """
                {"alg":"HS256","typ":"JWT"}
                """.trim();

            String roles = identity.roles().stream()
                .sorted()
                .map(AuthenticationArchitecture::jsonString)
                .reduce((a, b) -> a + "," + b)
                .orElse("");

            String payload = "{\"sub\":" +
                jsonString(identity.userId()) +
                ",\"roles\":[" + roles + "]" +
                ",\"iat\":" + now +
                ",\"exp\":" + (now + lifetimeSeconds) +
                ",\"jti\":" + jsonString(identifier) +
                ",\"iss\":\"enterprise-security\"" +
                ",\"aud\":\"enterprise-api\"}";

            String input = base64Url(header.getBytes(StandardCharsets.UTF_8))
                + "."
                + base64Url(payload.getBytes(StandardCharsets.UTF_8));

            return input + "." + base64Url(hmac(input));
        }

        TokenClaims verify(String token) {
            String[] parts = token.split("\\.", -1);

            if (parts.length != 3) {
                throw new SecurityException("Malformed JWT");
            }

            String input = parts[0] + "." + parts[1];

            byte[] expected = hmac(input);
            byte[] actual;

            try {
                actual = Base64.getUrlDecoder().decode(parts[2]);
            } catch (IllegalArgumentException exception) {
                throw new SecurityException("Invalid JWT signature encoding");
            }

            if (!MessageDigest.isEqual(expected, actual)) {
                throw new SecurityException("JWT signature mismatch");
            }

            String header = new String(
                Base64.getUrlDecoder().decode(parts[0]),
                StandardCharsets.UTF_8
            );

            String payload = new String(
                Base64.getUrlDecoder().decode(parts[1]),
                StandardCharsets.UTF_8
            );

            if (!header.equals("{\"alg\":\"HS256\",\"typ\":\"JWT\"}")) {
                throw new SecurityException("Unsupported JWT header");
            }

            String subject = jsonField(payload, "sub");
            String issuer = jsonField(payload, "iss");
            String audience = jsonField(payload, "aud");
            String identifier = jsonField(payload, "jti");

            long issuedAt = numericField(payload, "iat");
            long expiresAt = numericField(payload, "exp");

            long now = System.currentTimeMillis() / 1000;

            if (!"enterprise-security".equals(issuer) ||
                !"enterprise-api".equals(audience)) {
                throw new SecurityException("Invalid JWT issuer or audience");
            }

            if (expiresAt <= now ||
                issuedAt > now + 30 ||
                issuedAt >= expiresAt) {
                throw new SecurityException("JWT expired or invalid");
            }

            if (revokedIdentifiers.contains(identifier)) {
                throw new SecurityException("JWT revoked");
            }

            return new TokenClaims(
                subject,
                extractRoles(payload),
                issuedAt,
                expiresAt,
                identifier
            );
        }

        void revoke(String token) {
            TokenClaims claims = verify(token);
            revokedIdentifiers.add(claims.identifier());
        }

        private byte[] hmac(String input) {
            try {
                Mac mac = Mac.getInstance("HmacSHA256");

                mac.init(new SecretKeySpec(secret, "HmacSHA256"));

                return mac.doFinal(input.getBytes(StandardCharsets.UTF_8));

            } catch (Exception exception) {
                throw new SecurityException("JWT signing failure");
            }
        }
    }

    static class TokenService {

        private static class StoredToken {
            final String userId;
            final String familyId;
            final TokenType type;
            final long expiresAt;

            volatile boolean revoked;

            StoredToken(
                String userId,
                String familyId,
                TokenType type,
                long expiresAt
            ) {
                this.userId = userId;
                this.familyId = familyId;
                this.type = type;
                this.expiresAt = expiresAt;
            }
        }

        private final Map<String, StoredToken> tokens =
            new ConcurrentHashMap<>();

        private final Set<String> compromisedFamilies =
            ConcurrentHashMap.newKeySet();

        private final AccountService accounts;

        TokenService(AccountService accounts) {
            this.accounts = accounts;
        }

        String issue(
            String userId,
            TokenType type,
            int lifetime,
            String familyId
        ) {
            if (lifetime <= 0 || lifetime > 2592000) {
                throw new SecurityException("Invalid token lifetime");
            }

            String token = randomToken(48);

            tokens.put(
                sha256(token),
                new StoredToken(
                    userId,
                    familyId == null ? randomToken(16) : familyId,
                    type,
                    System.currentTimeMillis() + lifetime * 1000L
                )
            );

            return token;
        }

        StoredToken validate(String token, TokenType expectedType) {
            StoredToken record = tokens.get(sha256(token));

            if (record == null ||
                record.revoked ||
                record.type != expectedType ||
                record.expiresAt <= System.currentTimeMillis() ||
                compromisedFamilies.contains(record.familyId) ||
                !accounts.isActive(record.userId)) {
                throw new SecurityException("Invalid token");
            }

            return record;
        }

        synchronized List<String> rotate(String refreshToken) {
            StoredToken old = tokens.get(sha256(refreshToken));

            if (old == null || old.type != TokenType.REFRESH) {
                throw new SecurityException("Unknown refresh token");
            }

            if (old.revoked) {
                compromisedFamilies.add(old.familyId);

                tokens.values().stream()
                    .filter(token -> token.familyId.equals(old.familyId))
                    .forEach(token -> token.revoked = true);

                throw new SecurityException("Refresh token replay detected");
            }

            validate(refreshToken, TokenType.REFRESH);

            old.revoked = true;

            String access = issue(
                old.userId,
                TokenType.ACCESS,
                900,
                old.familyId
            );

            String refresh = issue(
                old.userId,
                TokenType.REFRESH,
                604800,
                old.familyId
            );

            return List.of(access, refresh);
        }
    }

    static class OAuthService {

        private record Transaction(
            String challenge,
            String redirectUri,
            long expiresAt
        ) {}

        private final Map<String, Transaction> transactions =
            new ConcurrentHashMap<>();

        private final Set<String> consumedStates =
            ConcurrentHashMap.newKeySet();

        Map<String, String> begin(
            String redirectUri,
            String verifier
        ) {
            if (!"https://client.example/callback".equals(redirectUri)) {
                throw new SecurityException("Unregistered redirect URI");
            }

            if (verifier == null ||
                verifier.length() < 43 ||
                verifier.length() > 128) {
                throw new SecurityException("Invalid PKCE verifier");
            }

            String state = randomToken(32);
            String challenge = base64Url(sha256Bytes(verifier));

            transactions.put(
                state,
                new Transaction(
                    challenge,
                    redirectUri,
                    System.currentTimeMillis() + 300000
                )
            );

            return Map.of(
                "state", state,
                "challenge", challenge
            );
        }

        OAuthResult complete(String state, String verifier) {
            Transaction transaction = transactions.get(state);

            if (transaction == null || consumedStates.contains(state)) {
                throw new SecurityException("Invalid OAuth state");
            }

            if (transaction.expiresAt() <= System.currentTimeMillis()) {
                throw new SecurityException("OAuth transaction expired");
            }

            String candidate = base64Url(sha256Bytes(verifier));

            if (!constantTimeEquals(transaction.challenge(), candidate)) {
                throw new SecurityException("PKCE verification failed");
            }

            // Atomic state consumption prevents concurrent callback reuse.
            if (!consumedStates.add(state)) {
                throw new SecurityException("OAuth state already consumed");
            }

            transactions.remove(state);

            return new OAuthResult(
                transaction.redirectUri(),
                true
            );
        }
    }

    static class AccountService {

        private final Map<String, Account> accounts =
            new ConcurrentHashMap<>();

        private final SessionService sessions = new SessionService();

        UserIdentity register(
            String username,
            char[] password,
            Set<String> roles
        ) {
            if (username == null ||
                !username.matches("[a-zA-Z0-9._-]{3,64}")) {
                throw new SecurityException("Invalid username");
            }

            if (roles == null || roles.isEmpty()) {
                throw new SecurityException("Roles are required");
            }

            Credentials credentials = PasswordService.hash(password);

            Account account = new Account(
                randomToken(16),
                username.toLowerCase(),
                credentials,
                roles
            );

            if (accounts.putIfAbsent(account.username, account) != null) {
                throw new SecurityException("Duplicate account");
            }

            return account.identity();
        }

        synchronized UserIdentity authenticate(
            String username,
            char[] password
        ) {
            Account account = accounts.get(username.toLowerCase());

            if (account == null ||
                account.status != AccountStatus.ACTIVE) {
                throw new SecurityException("Invalid credentials");
            }

            if (account.failedAttempts.get() >= MAX_FAILED_ATTEMPTS) {
                account.status = AccountStatus.LOCKED;
                sessions.revokeUser(account.id);

                throw new SecurityException("Account locked");
            }

            if (!PasswordService.verify(password, account.credentials)) {
                if (account.failedAttempts.incrementAndGet()
                    >= MAX_FAILED_ATTEMPTS) {
                    account.status = AccountStatus.LOCKED;
                    sessions.revokeUser(account.id);
                }

                throw new SecurityException("Invalid credentials");
            }

            account.failedAttempts.set(0);

            return account.identity();
        }

        boolean isActive(String userId) {
            return accounts.values().stream()
                .anyMatch(account ->
                    account.id.equals(userId) &&
                    account.status == AccountStatus.ACTIVE
                );
        }

        UserIdentity getById(String userId) {
            return accounts.values().stream()
                .filter(account -> account.id.equals(userId))
                .findFirst()
                .map(Account::identity)
                .orElseThrow(() -> new SecurityException("Account not found"));
        }

        SessionService sessions() {
            return sessions;
        }
    }

    static class AuthorizationPolicy {

        private final Map<String, Set<String>> permissions;

        AuthorizationPolicy(Map<String, Set<String>> permissions) {
            Map<String, Set<String>> copy = new HashMap<>();

            permissions.forEach(
                (resource, roles) -> copy.put(
                    resource,
                    Set.copyOf(roles)
                )
            );

            this.permissions = Collections.unmodifiableMap(copy);
        }

        ReviewResult evaluate(
            UserIdentity user,
            String resource
        ) {
            if (user == null) {
                return ReviewResult.UNAUTHENTICATED;
            }

            if (user.status() != AccountStatus.ACTIVE) {
                return ReviewResult.ACCOUNT_DISABLED;
            }

            Set<String> permitted = permissions.get(resource);

            if (permitted == null) {
                return ReviewResult.FORBIDDEN;
            }

            boolean allowed = user.roles().stream()
                .anyMatch(permitted::contains);

            return allowed
                ? ReviewResult.ALLOW
                : ReviewResult.FORBIDDEN;
        }
    }

    static class AuditService {

        private final List<String> events =
            Collections.synchronizedList(new ArrayList<>());

        void record(String event, String subject) {
            events.add(
                System.currentTimeMillis() +
                " | " + event +
                " | " + subject
            );
        }

        List<String> events() {
            synchronized (events) {
                return List.copyOf(events);
            }
        }
    }

    static String randomToken(int bytes) {
        byte[] value = new byte[bytes];
        RANDOM.nextBytes(value);

        return Base64.getUrlEncoder()
            .withoutPadding()
            .encodeToString(value);
    }

    static byte[] sha256Bytes(String value) {
        try {
            return MessageDigest.getInstance("SHA-256")
                .digest(value.getBytes(StandardCharsets.UTF_8));
        } catch (Exception exception) {
            throw new SecurityException("SHA-256 unavailable");
        }
    }

    static String sha256(String value) {
        return Base64.getUrlEncoder()
            .withoutPadding()
            .encodeToString(sha256Bytes(value));
    }

    static String base64Url(byte[] value) {
        return Base64.getUrlEncoder()
            .withoutPadding()
            .encodeToString(value);
    }

    static boolean constantTimeEquals(String first, String second) {
        return MessageDigest.isEqual(
            first.getBytes(StandardCharsets.UTF_8),
            second.getBytes(StandardCharsets.UTF_8)
        );
    }

    static String jsonString(String value) {
        return "\"" + value
            .replace("\\", "\\\\")
            .replace("\"", "\\\"") + "\"";
    }

    static String jsonField(String json, String field) {
        java.util.regex.Matcher matcher =
            java.util.regex.Pattern.compile(
                "\"" + field + "\"\\s*:\\s*\"([^\"]*)\""
            ).matcher(json);

        if (!matcher.find()) {
            throw new SecurityException("Missing JWT field: " + field);
        }

        return matcher.group(1);
    }

    static long numericField(String json, String field) {
        java.util.regex.Matcher matcher =
            java.util.regex.Pattern.compile(
                "\"" + field + "\"\\s*:\\s*(\\d+)"
            ).matcher(json);

        if (!matcher.find()) {
            throw new SecurityException("Missing numeric JWT field");
        }

        return Long.parseLong(matcher.group(1));
    }

    static Set<String> extractRoles(String payload) {
        java.util.regex.Matcher matcher =
            java.util.regex.Pattern.compile("\"roles\"\\s*:\\s*\\[(.*?)\\]")
                .matcher(payload);

        if (!matcher.find()) {
            throw new SecurityException("Missing roles");
        }

        Set<String> roles = new HashSet<>();

        java.util.regex.Matcher values =
            java.util.regex.Pattern.compile("\"([^\"]+)\"")
                .matcher(matcher.group(1));

        while (values.find()) {
            roles.add(values.group(1));
        }

        return roles;
    }

    static void require(boolean condition, String message) {
        if (!condition) {
            throw new AssertionError(message);
        }
    }

    public static void main(String[] args) {

        try {
            AccountService accounts = new AccountService();

            AuditService audit = new AuditService();

            UserIdentity admin = accounts.register(
                "enterprise_admin",
                "Strong-Enterprise-Password-2026!".toCharArray(),
                Set.of("user", "admin", "security")
            );

            UserIdentity authenticated = accounts.authenticate(
                "enterprise_admin",
                "Strong-Enterprise-Password-2026!".toCharArray()
            );

            audit.record("AUTHENTICATION_SUCCESS", authenticated.userId());

            SessionSnapshot session = accounts.sessions().create(
                authenticated.userId(),
                1800
            );

            accounts.sessions().validate(
                session.sessionId(),
                session.csrfToken(),
                true
            );

            JWTService jwt = new JWTService(
                java.security.SecureRandom.getSeed(32)
            );

            String jwtToken = jwt.sign(authenticated, 900);

            TokenClaims claims = jwt.verify(jwtToken);

            require(
                claims.subject().equals(admin.userId()),
                "JWT subject mismatch"
            );

            jwt.revoke(jwtToken);

            boolean jwtRevoked = false;

            try {
                jwt.verify(jwtToken);
            } catch (SecurityException exception) {
                jwtRevoked = true;
            }

            require(jwtRevoked, "JWT revocation failed");

            TokenService tokens = new TokenService(accounts);

            String refresh = tokens.issue(
                admin.userId(),
                TokenType.REFRESH,
                3600,
                null
            );

            List<String> rotated = tokens.rotate(refresh);

            tokens.validate(rotated.get(0), TokenType.ACCESS);

            boolean replayDetected = false;

            try {
                tokens.rotate(refresh);
            } catch (SecurityException exception) {
                replayDetected = true;
            }

            require(replayDetected, "Refresh replay not detected");

            boolean compromisedFamilyRejected = false;

            try {
                tokens.validate(rotated.get(0), TokenType.ACCESS);
            } catch (SecurityException exception) {
                compromisedFamilyRejected = true;
            }

            require(
                compromisedFamilyRejected,
                "Compromised token family remained valid"
            );

            OAuthService oauth = new OAuthService();

            String verifier = randomToken(48);

            Map<String, String> transaction = oauth.begin(
                "https://client.example/callback",
                verifier
            );

            OAuthResult result = oauth.complete(
                transaction.get("state"),
                verifier
            );

            require(result.authenticated(), "OAuth validation failed");

            AuthorizationPolicy policy = new AuthorizationPolicy(
                Map.of(
                    "security/configuration", Set.of("admin", "security"),
                    "finance/reports", Set.of("finance")
                )
            );

            require(
                policy.evaluate(
                    authenticated,
                    "security/configuration"
                ) == ReviewResult.ALLOW,
                "Admin authorization failed"
            );

            require(
                policy.evaluate(
                    authenticated,
                    "finance/reports"
                ) == ReviewResult.FORBIDDEN,
                "Unauthorized resource access permitted"
            );

            accounts.sessions().revoke(session.sessionId());

            audit.record("SESSION_REVOKED", admin.userId());

            System.out.println("ENTERPRISE AUTHENTICATION TESTS PASSED");
            System.out.println("Identity registration: SUCCESS");
            System.out.println("Password authentication: SUCCESS");
            System.out.println("Session and CSRF validation: SUCCESS");
            System.out.println("JWT signing and revocation: SUCCESS");
            System.out.println("Refresh rotation and replay detection: SUCCESS");
            System.out.println("OAuth PKCE: SUCCESS");
            System.out.println("RBAC policy evaluation: SUCCESS");
            System.out.println("Audit events: " + audit.events().size());

        } catch (Exception exception) {
            System.err.println(
                "Authentication system failure: " +
                exception.getMessage()
            );

            System.exit(1);
        }
    }
}
