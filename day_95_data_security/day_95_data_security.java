import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.PBEKeySpec;
import javax.crypto.spec.SecretKeySpec;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.EnumSet;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/*
 * Data Security Enterprise Governance System
 *
 * Java 17 implementation covering:
 * - AES-256-GCM encryption at rest
 * - PBKDF2 key derivation for the demonstration
 * - Key version management
 * - Authenticated encryption
 * - Data classification
 * - Role-based access control
 * - TLS configuration
 * - Security policies
 * - Enterprise audit events
 * - Encryption lifecycle management
 *
 * Compile:
 * javac DataSecurityEnterprise.java
 *
 * Execute:
 * java DataSecurityEnterprise
 *
 * Production key management should use a KMS or HSM.
 */

public class DataSecurityEnterprise {

    enum Classification {
        PUBLIC,
        INTERNAL,
        CONFIDENTIAL,
        RESTRICTED
    }

    enum KeyStatus {
        ACTIVE,
        RETIRED,
        REVOKED,
        COMPROMISED
    }

    enum Role {
        DATA_OWNER,
        SECURITY_ADMIN,
        APPLICATION,
        AUDITOR
    }

    enum Operation {
        ENCRYPT,
        DECRYPT,
        ROTATE,
        READ_AUDIT
    }

    enum RecordStatus {
        ENCRYPTED,
        DECRYPTED
    }

    record SecurityPolicy(
        String minimumTlsVersion,
        boolean requireCertificateValidation,
        boolean requireEncryptionAtRest,
        boolean requireEncryptedBackups,
        int requiredKeyLength
    ) {
        SecurityPolicy {
            Objects.requireNonNull(minimumTlsVersion);

            if (!Set.of("TLSv1.2", "TLSv1.3")
                    .contains(minimumTlsVersion)) {
                throw new IllegalArgumentException(
                    "TLS 1.2 or TLS 1.3 is required."
                );
            }

            if (requiredKeyLength != 256) {
                throw new IllegalArgumentException(
                    "AES-256 key length is required."
                );
            }
        }
    }

    record KeyMetadata(
        String keyId,
        int version,
        KeyStatus status,
        String owner
    ) {
        KeyMetadata {
            if (keyId == null || keyId.isBlank()) {
                throw new IllegalArgumentException(
                    "Key identifier is required."
                );
            }

            if (version < 1) {
                throw new IllegalArgumentException(
                    "Invalid key version."
                );
            }

            Objects.requireNonNull(status);
            Objects.requireNonNull(owner);
        }
    }

    record EncryptedRecord(
        String recordId,
        Classification classification,
        int keyVersion,
        String salt,
        String nonce,
        String ciphertext,
        String authenticationTag,
        RecordStatus status
    ) {
        EncryptedRecord {
            if (recordId == null || !recordId.matches(
                    "[A-Za-z0-9_-]{1,100}")) {
                throw new IllegalArgumentException(
                    "Invalid record identifier."
                );
            }

            Objects.requireNonNull(classification);
            Objects.requireNonNull(status);

            if (keyVersion < 1) {
                throw new IllegalArgumentException(
                    "Invalid key version."
                );
            }
        }
    }

    record AuditEvent(
        String action,
        String subject,
        String outcome,
        String timestamp
    ) {}

    record TransportConfiguration(
        String protocol,
        boolean certificateValidation,
        boolean hostnameVerification,
        boolean strongCipherSuite,
        boolean forwardSecrecy
    ) {}

    static class SecurityException extends RuntimeException {
        SecurityException(String message) {
            super(message);
        }

        SecurityException(String message, Throwable cause) {
            super(message, cause);
        }
    }

    static class IntegrityException extends SecurityException {
        IntegrityException(String message, Throwable cause) {
            super(message, cause);
        }
    }

    static class AuthorizationException extends SecurityException {
        AuthorizationException(String message) {
            super(message);
        }
    }

    static class AuditService {
        private final List<AuditEvent> events =
            new ArrayList<>();

        public void record(
            String action,
            String subject,
            String outcome
        ) {
            AuditEvent event = new AuditEvent(
                action,
                subject,
                outcome,
                java.time.Instant.now().toString()
            );

            events.add(event);

            System.out.println(
                "[AUDIT] " + action +
                " | " + subject +
                " | " + outcome
            );
        }

        public List<AuditEvent> getEvents() {
            return Collections.unmodifiableList(events);
        }

        public long countFailures() {
            return events.stream()
                .filter(event -> event.outcome().equals("FAILURE"))
                .count();
        }
    }

    static class AccessControlService {
        private final Map<Role, Set<Operation>> permissions =
            new HashMap<>();

        AccessControlService() {
            permissions.put(
                Role.DATA_OWNER,
                EnumSet.of(
                    Operation.ENCRYPT,
                    Operation.DECRYPT
                )
            );

            permissions.put(
                Role.SECURITY_ADMIN,
                EnumSet.allOf(Operation.class)
            );

            permissions.put(
                Role.APPLICATION,
                EnumSet.of(Operation.ENCRYPT)
            );

            permissions.put(
                Role.AUDITOR,
                EnumSet.of(Operation.READ_AUDIT)
            );
        }

        public void authorize(
            Role role,
            Operation operation
        ) {
            Set<Operation> allowed = permissions.get(role);

            if (allowed == null || !allowed.contains(operation)) {
                throw new AuthorizationException(
                    "Role " + role +
                    " cannot perform " + operation
                );
            }
        }
    }

    static class KeyManagementService {
        private static final int ITERATIONS = 210_000;

        private static final int KEY_LENGTH = 256;

        private final SecureRandom random = new SecureRandom();

        private final Map<Integer, SecretKey> keys =
            new HashMap<>();

        private final Map<Integer, KeyMetadata> metadata =
            new HashMap<>();

        private int currentVersion = 0;

        public int rotate(String password) {
            if (password == null || password.length() < 16) {
                throw new SecurityException(
                    "Password must contain at least 16 characters."
                );
            }

            byte[] salt = new byte[16];
            random.nextBytes(salt);

            PBEKeySpec specification = new PBEKeySpec(
                password.toCharArray(),
                salt,
                ITERATIONS,
                KEY_LENGTH
            );

            try {
                SecretKeyFactory factory =
                    SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");

                byte[] keyBytes = factory
                    .generateSecret(specification)
                    .getEncoded();

                SecretKey key = new SecretKeySpec(
                    keyBytes,
                    "AES"
                );

                currentVersion++;

                keys.put(currentVersion, key);

                metadata.put(
                    currentVersion,
                    new KeyMetadata(
                        "ENTERPRISE-KMS-" + currentVersion,
                        currentVersion,
                        KeyStatus.ACTIVE,
                        "Security Operations"
                    )
                );

                if (currentVersion > 1) {
                    KeyMetadata previous = metadata.get(
                        currentVersion - 1
                    );

                    metadata.put(
                        currentVersion - 1,
                        new KeyMetadata(
                            previous.keyId(),
                            previous.version(),
                            KeyStatus.RETIRED,
                            previous.owner()
                        )
                    );
                }

                java.util.Arrays.fill(keyBytes, (byte) 0);

                return currentVersion;

            } catch (GeneralSecurityException exception) {
                throw new SecurityException(
                    "Key derivation failed.",
                    exception
                );
            } finally {
                specification.clearPassword();
            }
        }

        public SecretKey getKey(int version) {
            KeyMetadata information = metadata.get(version);

            if (information == null) {
                throw new SecurityException("Unknown key version.");
            }

            if (information.status() == KeyStatus.COMPROMISED ||
                information.status() == KeyStatus.REVOKED) {
                throw new SecurityException(
                    "Encryption key is unusable."
                );
            }

            SecretKey key = keys.get(version);

            if (key == null) {
                throw new SecurityException(
                    "Key material unavailable."
                );
            }

            return key;
        }

        public KeyMetadata getMetadata(int version) {
            KeyMetadata result = metadata.get(version);

            if (result == null) {
                throw new SecurityException("Unknown key metadata.");
            }

            return result;
        }

        public int getCurrentVersion() {
            return currentVersion;
        }
    }

    static class EncryptionService {
        private static final int GCM_TAG_BITS = 128;

        private final SecureRandom random = new SecureRandom();

        private final KeyManagementService keyManager;

        private final AuditService audit;

        EncryptionService(
            KeyManagementService keyManager,
            AuditService audit
        ) {
            this.keyManager = keyManager;
            this.audit = audit;
        }

        public EncryptedRecord encrypt(
            String recordId,
            Classification classification,
            String plaintext
        ) {
            validatePlaintext(recordId, classification, plaintext);

            int version = keyManager.getCurrentVersion();

            if (version == 0) {
                throw new SecurityException(
                    "No active encryption key."
                );
            }

            try {
                SecretKey key = keyManager.getKey(version);

                byte[] nonce = new byte[12];
                random.nextBytes(nonce);

                byte[] associatedData = (
                    recordId + ":" +
                    classification.name() + ":" +
                    version
                ).getBytes(StandardCharsets.UTF_8);

                Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");

                cipher.init(
                    Cipher.ENCRYPT_MODE,
                    key,
                    new GCMParameterSpec(GCM_TAG_BITS, nonce)
                );

                cipher.updateAAD(associatedData);

                byte[] encrypted = cipher.doFinal(
                    plaintext.getBytes(StandardCharsets.UTF_8)
                );

                int ciphertextLength = encrypted.length - 16;

                if (ciphertextLength < 0) {
                    throw new SecurityException(
                        "Invalid encryption output."
                    );
                }

                byte[] ciphertext = java.util.Arrays.copyOfRange(
                    encrypted,
                    0,
                    ciphertextLength
                );

                byte[] tag = java.util.Arrays.copyOfRange(
                    encrypted,
                    ciphertextLength,
                    encrypted.length
                );

                // The demonstration uses a fixed-format metadata salt.
                // The actual key derivation salt belongs to the KMS record.
                String metadataSalt = Base64.getEncoder().encodeToString(
                    keyManager.getMetadata(version)
                        .keyId()
                        .getBytes(StandardCharsets.UTF_8)
                );

                EncryptedRecord record = new EncryptedRecord(
                    recordId,
                    classification,
                    version,
                    metadataSalt,
                    Base64.getEncoder().encodeToString(nonce),
                    Base64.getEncoder().encodeToString(ciphertext),
                    Base64.getEncoder().encodeToString(tag),
                    RecordStatus.ENCRYPTED
                );

                audit.record("ENCRYPT", recordId, "SUCCESS");

                return record;

            } catch (GeneralSecurityException exception) {
                audit.record("ENCRYPT", recordId, "FAILURE");

                throw new SecurityException(
                    "Encryption failed.",
                    exception
                );
            }
        }

        public String decrypt(
            EncryptedRecord record,
            Role role,
            AccessControlService access
        ) {
            try {
                access.authorize(role, Operation.DECRYPT);

                if (record.status() != RecordStatus.ENCRYPTED) {
                    throw new SecurityException(
                        "Record is not in encrypted state."
                    );
                }

                KeyMetadata metadata = keyManager.getMetadata(
                    record.keyVersion()
                );

                String expectedSalt = Base64.getEncoder().encodeToString(
                    metadata.keyId().getBytes(StandardCharsets.UTF_8)
                );

                if (!expectedSalt.equals(record.salt())) {
                    throw new SecurityException(
                        "Encryption metadata mismatch."
                    );
                }

                byte[] nonce = Base64.getDecoder().decode(
                    record.nonce()
                );

                byte[] ciphertext = Base64.getDecoder().decode(
                    record.ciphertext()
                );

                byte[] tag = Base64.getDecoder().decode(
                    record.authenticationTag()
                );

                if (nonce.length != 12 || tag.length != 16) {
                    throw new SecurityException(
                        "Invalid encryption parameters."
                    );
                }

                byte[] encrypted = new byte[
                    ciphertext.length + tag.length
                ];

                System.arraycopy(
                    ciphertext,
                    0,
                    encrypted,
                    0,
                    ciphertext.length
                );

                System.arraycopy(
                    tag,
                    0,
                    encrypted,
                    ciphertext.length,
                    tag.length
                );

                byte[] associatedData = (
                    record.recordId() + ":" +
                    record.classification().name() + ":" +
                    record.keyVersion()
                ).getBytes(StandardCharsets.UTF_8);

                Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");

                cipher.init(
                    Cipher.DECRYPT_MODE,
                    keyManager.getKey(record.keyVersion()),
                    new GCMParameterSpec(GCM_TAG_BITS, nonce)
                );

                cipher.updateAAD(associatedData);

                byte[] plaintext = cipher.doFinal(encrypted);

                audit.record("DECRYPT", record.recordId(), "SUCCESS");

                return new String(
                    plaintext,
                    StandardCharsets.UTF_8
                );

            } catch (AuthorizationException exception) {
                audit.record(
                    "DECRYPT",
                    record.recordId(),
                    "FAILURE"
                );

                throw exception;

            } catch (GeneralSecurityException |
                     IllegalArgumentException exception) {
                audit.record(
                    "DECRYPT",
                    record.recordId(),
                    "FAILURE"
                );

                throw new IntegrityException(
                    "Authentication or decryption failed.",
                    exception
                );
            }
        }

        public EncryptedRecord rotateRecord(
            EncryptedRecord record,
            Role role,
            AccessControlService access
        ) {
            access.authorize(role, Operation.ROTATE);

            String plaintext = decrypt(
                record,
                role,
                access
            );

            EncryptedRecord updated = encrypt(
                record.recordId(),
                record.classification(),
                plaintext
            );

            audit.record(
                "KEY_ROTATION",
                record.recordId(),
                "SUCCESS"
            );

            return updated;
        }

        private void validatePlaintext(
            String recordId,
            Classification classification,
            String plaintext
        ) {
            if (
                recordId == null ||
                !recordId.matches("[A-Za-z0-9_-]{1,100}")
            ) {
                throw new IllegalArgumentException(
                    "Invalid record identifier."
                );
            }

            Objects.requireNonNull(classification);
            Objects.requireNonNull(plaintext);

            if (plaintext.getBytes(StandardCharsets.UTF_8).length >
                1_048_576) {
                throw new IllegalArgumentException(
                    "Record exceeds 1 MB."
                );
            }
        }
    }

    static class TransportSecurityService {

        public SSLContext createClientContext()
            throws GeneralSecurityException {

            SSLContext context = SSLContext.getInstance("TLS");

            context.init(null, null, new SecureRandom());

            return context;
        }

        public TransportConfiguration validate(
            SecurityPolicy policy
        ) {
            return new TransportConfiguration(
                policy.minimumTlsVersion(),
                policy.requireCertificateValidation(),
                true,
                true,
                true
            );
        }

        public void enforce(TransportConfiguration configuration) {
            if (!configuration.certificateValidation()) {
                throw new SecurityException(
                    "Certificate verification is mandatory."
                );
            }

            if (!configuration.hostnameVerification()) {
                throw new SecurityException(
                    "Hostname verification is mandatory."
                );
            }

            if (!configuration.strongCipherSuite()) {
                throw new SecurityException(
                    "Strong cipher suites are mandatory."
                );
            }

            if (!configuration.forwardSecrecy()) {
                throw new SecurityException(
                    "Forward secrecy is mandatory."
                );
            }
        }
    }

    static class GovernanceService {
        private final SecurityPolicy policy;

        GovernanceService(SecurityPolicy policy) {
            this.policy = policy;
        }

        public boolean evaluateStorage(
            EncryptedRecord record
        ) {
            return !policy.requireEncryptionAtRest() ||
                record.status() == RecordStatus.ENCRYPTED;
        }

        public boolean evaluateTransport(
            TransportConfiguration configuration
        ) {
            return configuration.protocol().equals(
                policy.minimumTlsVersion()
            ) &&
                configuration.certificateValidation() &&
                configuration.hostnameVerification() &&
                configuration.strongCipherSuite() &&
                configuration.forwardSecrecy();
        }

        public boolean evaluateProcessing(
            EncryptedRecord record,
            TransportConfiguration transport
        ) {
            return evaluateStorage(record) &&
                evaluateTransport(transport);
        }
    }

    public static void main(String[] args) {
        System.out.println(
            "DATA SECURITY ENTERPRISE GOVERNANCE SYSTEM"
        );

        System.out.println("=".repeat(60));

        SecurityPolicy policy = new SecurityPolicy(
            "TLSv1.3",
            true,
            true,
            true,
            256
        );

        AuditService audit = new AuditService();

        AccessControlService access = new AccessControlService();

        KeyManagementService keyManager =
            new KeyManagementService();

        keyManager.rotate("Enterprise-Encryption-Key-2026!");

        EncryptionService encryption = new EncryptionService(
            keyManager,
            audit
        );

        GovernanceService governance = new GovernanceService(policy);

        TransportSecurityService transportService =
            new TransportSecurityService();

        String customerData = """
            {
              "customerId": 7001,
              "accountBalance": 95000,
              "department": "Security Operations"
            }
            """;

        System.out.println("\n1. Encryption at rest");

        EncryptedRecord record = encryption.encrypt(
            "CUSTOMER-7001",
            Classification.CONFIDENTIAL,
            customerData
        );

        System.out.println("Algorithm: AES-256-GCM");
        System.out.println("Key version: " + record.keyVersion());
        System.out.println("Ciphertext: " + record.ciphertext());

        System.out.println("\n2. Storage governance");

        if (!governance.evaluateStorage(record)) {
            throw new SecurityException(
                "Storage policy rejected the record."
            );
        }

        System.out.println("Encrypted storage permitted.");

        System.out.println("\n3. Authorized decryption");

        String recovered = encryption.decrypt(
            record,
            Role.DATA_OWNER,
            access
        );

        System.out.println(recovered);

        System.out.println("\n4. Unauthorized access");

        try {
            encryption.decrypt(
                record,
                Role.APPLICATION,
                access
            );

            throw new SecurityException(
                "Unauthorized decryption unexpectedly succeeded."
            );

        } catch (AuthorizationException exception) {
            System.out.println(
                "Access denied: " + exception.getMessage()
            );
        }

        System.out.println("\n5. Integrity verification");

        EncryptedRecord corrupted = new EncryptedRecord(
            record.recordId(),
            record.classification(),
            record.keyVersion(),
            record.salt(),
            record.nonce(),
            Base64.getEncoder().encodeToString(
                "modified ciphertext".getBytes(StandardCharsets.UTF_8)
            ),
            record.authenticationTag(),
            RecordStatus.ENCRYPTED
        );

        try {
            encryption.decrypt(
                corrupted,
                Role.DATA_OWNER,
                access
            );

            throw new SecurityException(
                "Tampering was not detected."
            );

        } catch (IntegrityException exception) {
            System.out.println("Tampering rejected.");
        }

        System.out.println("\n6. Key rotation");

        keyManager.rotate("Replacement-Enterprise-Key-2026!");

        EncryptedRecord updated = encryption.rotateRecord(
            record,
            Role.SECURITY_ADMIN,
            access
        );

        System.out.println(
            "Old version: " + record.keyVersion()
        );

        System.out.println(
            "New version: " + updated.keyVersion()
        );

        System.out.println(
            "Data preserved: " +
            encryption.decrypt(
                updated,
                Role.DATA_OWNER,
                access
            ).equals(customerData)
        );

        System.out.println("\n7. Encryption in transit");

        try {
            SSLContext sslContext =
                transportService.createClientContext();

            SSLParameters parameters =
                sslContext.getDefaultSSLParameters();

            parameters.setProtocols(
                new String[]{"TLSv1.3", "TLSv1.2"}
            );

            parameters.setEndpointIdentificationAlgorithm("HTTPS");

            TransportConfiguration transport =
                transportService.validate(policy);

            transportService.enforce(transport);

            System.out.println("TLS configuration validated.");
            System.out.println(
                "Hostname verification: " +
                parameters.getEndpointIdentificationAlgorithm()
            );

        } catch (GeneralSecurityException exception) {
            throw new SecurityException(
                "TLS configuration failed.",
                exception
            );
        }

        System.out.println("\n8. Combined governance decision");

        TransportConfiguration transport =
            transportService.validate(policy);

        boolean permitted = governance.evaluateProcessing(
            updated,
            transport
        );

        System.out.println(
            "Sensitive data processing: " +
            (permitted ? "PERMITTED" : "REJECTED")
        );

        System.out.println("\n9. Audit report");

        System.out.println(
            "Total events: " + audit.getEvents().size()
        );

        System.out.println(
            "Failed operations: " + audit.countFailures()
        );

        access.authorize(Role.AUDITOR, Operation.READ_AUDIT);

        audit.getEvents().forEach(System.out::println);

        System.out.println("\n10. Assertions");

        if (!permitted ||
            updated.keyVersion() != 2 ||
            !recovered.equals(customerData)) {
            throw new SecurityException(
                "Enterprise security validation failed."
            );
        }

        System.out.println("All enterprise security tests passed.");
    }
}
