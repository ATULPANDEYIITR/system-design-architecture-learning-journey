#include <algorithm>
#include <cstdint>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

/*
 * Data Security Governance Engine
 *
 * C++17 implementation of:
 * - Encryption-at-rest requirements
 * - Encryption-in-transit requirements
 * - Data classification
 * - Key lifecycle and rotation
 * - TLS configuration validation
 * - Access control
 * - Encryption policy evaluation
 * - Audit events
 * - Secure data handling decisions
 *
 * This is a policy and governance engine, not a cryptographic
 * implementation. Actual encryption must use a vetted cryptographic
 * library and a managed key service.
 */

enum class Classification {
    PUBLIC,
    INTERNAL,
    CONFIDENTIAL,
    RESTRICTED
};

enum class EncryptionAlgorithm {
    NONE,
    AES_256_GCM,
    CHACHA20_POLY1305
};

enum class TLSVersion {
    TLS_1_0,
    TLS_1_1,
    TLS_1_2,
    TLS_1_3
};

enum class KeyState {
    ACTIVE,
    RETIRED,
    REVOKED,
    COMPROMISED
};

enum class StorageLocation {
    DATABASE,
    FILE_SYSTEM,
    BACKUP,
    OBJECT_STORAGE
};

enum class AccessRole {
    DATA_OWNER,
    SECURITY_ADMIN,
    APPLICATION,
    AUDITOR,
    UNAUTHORIZED
};

struct EncryptionMetadata {
    EncryptionAlgorithm algorithm = EncryptionAlgorithm::NONE;
    std::string keyId;
    int keyVersion = 0;
    bool authenticated = false;
};

struct StorageResource {
    std::string resourceId;
    Classification classification;
    StorageLocation location;
    EncryptionMetadata encryption;
    bool encryptedBackup = false;
};

struct TransportSession {
    std::string sessionId;
    TLSVersion version;
    bool certificateValid;
    bool hostnameVerified;
    bool strongCipherSuite;
    bool forwardSecrecy;
};

struct EncryptionKey {
    std::string keyId;
    int version;
    KeyState state;
    std::string owner;
};

struct SecurityPolicy {
    bool requireEncryptionAtRest = true;
    bool requireEncryptionInTransit = true;
    bool requireAuthenticatedEncryption = true;
    bool requireEncryptedBackups = true;
    bool requireForwardSecrecy = true;
    TLSVersion minimumTLS = TLSVersion::TLS_1_2;
    int minimumKeyLength = 256;
};

struct SecurityDecision {
    bool permitted = false;
    std::vector<std::string> violations;
};

struct AuditEvent {
    std::string subject;
    std::string operation;
    std::string outcome;
};

class SecurityException : public std::runtime_error {
public:
    explicit SecurityException(const std::string& message)
        : std::runtime_error(message) {}
};

std::string toString(Classification classification) {
    switch (classification) {
        case Classification::PUBLIC: return "PUBLIC";
        case Classification::INTERNAL: return "INTERNAL";
        case Classification::CONFIDENTIAL: return "CONFIDENTIAL";
        case Classification::RESTRICTED: return "RESTRICTED";
    }

    throw SecurityException("Unknown classification.");
}

std::string toString(EncryptionAlgorithm algorithm) {
    switch (algorithm) {
        case EncryptionAlgorithm::NONE: return "NONE";
        case EncryptionAlgorithm::AES_256_GCM: return "AES-256-GCM";
        case EncryptionAlgorithm::CHACHA20_POLY1305:
            return "CHACHA20-POLY1305";
    }

    throw SecurityException("Unknown encryption algorithm.");
}

int tlsRank(TLSVersion version) {
    switch (version) {
        case TLSVersion::TLS_1_0: return 10;
        case TLSVersion::TLS_1_1: return 11;
        case TLSVersion::TLS_1_2: return 12;
        case TLSVersion::TLS_1_3: return 13;
    }

    throw SecurityException("Unknown TLS version.");
}

class KeyRegistry {
private:
    std::map<std::string, EncryptionKey> keys;

public:
    void registerKey(const EncryptionKey& key) {
        if (key.keyId.empty() || key.version < 1) {
            throw SecurityException("Invalid key metadata.");
        }

        if (keys.count(key.keyId)) {
            throw SecurityException("Duplicate key identifier.");
        }

        keys.emplace(key.keyId, key);
    }

    const EncryptionKey& get(const std::string& keyId) const {
        auto iterator = keys.find(keyId);

        if (iterator == keys.end()) {
            throw SecurityException("Encryption key not found.");
        }

        return iterator->second;
    }

    void changeState(
        const std::string& keyId,
        KeyState newState
    ) {
        auto iterator = keys.find(keyId);

        if (iterator == keys.end()) {
            throw SecurityException("Unknown key.");
        }

        if (iterator->second.state == KeyState::COMPROMISED &&
            newState == KeyState::ACTIVE) {
            throw SecurityException(
                "A compromised key cannot be reactivated."
            );
        }

        iterator->second.state = newState;
    }

    bool isUsable(const std::string& keyId) const {
        const auto& key = get(keyId);
        return key.state == KeyState::ACTIVE;
    }

    std::size_t size() const {
        return keys.size();
    }
};

class AccessController {
private:
    std::map<AccessRole, std::set<std::string>> permissions;

public:
    AccessController() {
        permissions[AccessRole::DATA_OWNER] = {
            "read", "encrypt", "decrypt"
        };

        permissions[AccessRole::SECURITY_ADMIN] = {
            "read", "encrypt", "decrypt", "rotate", "audit"
        };

        permissions[AccessRole::APPLICATION] = {
            "read", "encrypt"
        };

        permissions[AccessRole::AUDITOR] = {
            "audit"
        };
    }

    bool authorized(
        AccessRole role,
        const std::string& operation
    ) const {
        auto iterator = permissions.find(role);

        if (iterator == permissions.end()) {
            return false;
        }

        return iterator->second.count(operation) > 0;
    }
};

class AuditLog {
private:
    std::vector<AuditEvent> events;

public:
    void record(
        const std::string& subject,
        const std::string& operation,
        const std::string& outcome
    ) {
        events.push_back({
            subject,
            operation,
            outcome
        });
    }

    void print() const {
        for (const auto& event : events) {
            std::cout
                << event.operation
                << " | "
                << event.subject
                << " | "
                << event.outcome
                << '\n';
        }
    }

    std::size_t countFailures() const {
        return std::count_if(
            events.begin(),
            events.end(),
            [](const AuditEvent& event) {
                return event.outcome == "DENIED";
            }
        );
    }
};

class GovernanceEngine {
private:
    SecurityPolicy policy;
    const KeyRegistry& keyRegistry;
    const AccessController& accessController;
    AuditLog& audit;

    SecurityDecision evaluateStorage(
        const StorageResource& resource
    ) const {
        SecurityDecision decision;

        const auto& encryption = resource.encryption;

        if (
            policy.requireEncryptionAtRest &&
            encryption.algorithm == EncryptionAlgorithm::NONE
        ) {
            decision.violations.push_back(
                "Storage encryption is missing."
            );
        }

        if (encryption.algorithm != EncryptionAlgorithm::NONE) {
            if (!encryption.authenticated &&
                policy.requireAuthenticatedEncryption) {
                decision.violations.push_back(
                    "Authenticated encryption is required."
                );
            }

            if (encryption.keyId.empty()) {
                decision.violations.push_back(
                    "Encryption key identifier is missing."
                );
            } else {
                try {
                    const auto& key = keyRegistry.get(encryption.keyId);

                    if (key.state != KeyState::ACTIVE) {
                        decision.violations.push_back(
                            "Encryption key is not active."
                        );
                    }

                    if (key.version != encryption.keyVersion) {
                        decision.violations.push_back(
                            "Key version mismatch."
                        );
                    }
                } catch (const SecurityException&) {
                    decision.violations.push_back(
                        "Encryption key cannot be resolved."
                    );
                }
            }
        }

        if (
            policy.requireEncryptedBackups &&
            !resource.encryptedBackup
        ) {
            decision.violations.push_back(
                "Backup encryption is missing."
            );
        }

        decision.permitted = decision.violations.empty();

        return decision;
    }

    SecurityDecision evaluateTransport(
        const TransportSession& session
    ) const {
        SecurityDecision decision;

        if (
            tlsRank(session.version) <
            tlsRank(policy.minimumTLS)
        ) {
            decision.violations.push_back(
                "TLS version is below the minimum."
            );
        }

        if (!session.certificateValid) {
            decision.violations.push_back(
                "Server certificate validation failed."
            );
        }

        if (!session.hostnameVerified) {
            decision.violations.push_back(
                "Server hostname verification failed."
            );
        }

        if (!session.strongCipherSuite) {
            decision.violations.push_back(
                "Weak cipher suite detected."
            );
        }

        if (
            policy.requireForwardSecrecy &&
            !session.forwardSecrecy
        ) {
            decision.violations.push_back(
                "Forward secrecy is required."
            );
        }

        decision.permitted = decision.violations.empty();

        return decision;
    }

public:
    GovernanceEngine(
        SecurityPolicy securityPolicy,
        const KeyRegistry& registry,
        const AccessController& access,
        AuditLog& log
    )
        : policy(std::move(securityPolicy)),
          keyRegistry(registry),
          accessController(access),
          audit(log) {}

    SecurityDecision assessStorage(
        const StorageResource& resource,
        AccessRole role
    ) {
        if (!accessController.authorized(role, "read")) {
            audit.record(
                resource.resourceId,
                "ASSESS_STORAGE",
                "DENIED"
            );

            throw SecurityException(
                "Unauthorized storage assessment."
            );
        }

        SecurityDecision result = evaluateStorage(resource);

        audit.record(
            resource.resourceId,
            "ASSESS_STORAGE",
            result.permitted ? "ALLOWED" : "DENIED"
        );

        return result;
    }

    SecurityDecision assessTransport(
        const TransportSession& session,
        AccessRole role
    ) {
        if (!accessController.authorized(role, "read")) {
            audit.record(
                session.sessionId,
                "ASSESS_TRANSPORT",
                "DENIED"
            );

            throw SecurityException(
                "Unauthorized transport assessment."
            );
        }

        SecurityDecision result = evaluateTransport(session);

        audit.record(
            session.sessionId,
            "ASSESS_TRANSPORT",
            result.permitted ? "ALLOWED" : "DENIED"
        );

        return result;
    }

    void authorizeOperation(
        AccessRole role,
        const std::string& operation,
        const std::string& subject
    ) {
        bool permitted = accessController.authorized(
            role,
            operation
        );

        audit.record(
            subject,
            operation,
            permitted ? "ALLOWED" : "DENIED"
        );

        if (!permitted) {
            throw SecurityException(
                "Access denied for requested operation."
            );
        }
    }

    bool canProcessSensitiveData(
        const StorageResource& resource,
        const TransportSession& session,
        AccessRole role
    ) {
        const auto storage = assessStorage(resource, role);
        const auto transport = assessTransport(session, role);

        return storage.permitted && transport.permitted;
    }
};

void printDecision(
    const std::string& title,
    const SecurityDecision& decision
) {
    std::cout << "\n" << title << '\n';

    std::cout
        << "Decision: "
        << (decision.permitted ? "PERMITTED" : "REJECTED")
        << '\n';

    for (const auto& violation : decision.violations) {
        std::cout << "Violation: " << violation << '\n';
    }
}

int main() {
    try {
        std::cout
            << "DATA SECURITY GOVERNANCE ENGINE\n"
            << "====================================\n";

        KeyRegistry registry;

        registry.registerKey({
            "KMS-CUSTOMER-001",
            1,
            KeyState::ACTIVE,
            "Security Operations"
        });

        registry.registerKey({
            "KMS-OLD-002",
            1,
            KeyState::RETIRED,
            "Security Operations"
        });

        registry.registerKey({
            "KMS-COMPROMISED-003",
            1,
            KeyState::COMPROMISED,
            "Security Operations"
        });

        AccessController access;
        AuditLog audit;

        SecurityPolicy policy;

        GovernanceEngine engine(
            policy,
            registry,
            access,
            audit
        );

        StorageResource secureDatabase{
            "CUSTOMER-DB-001",
            Classification::CONFIDENTIAL,
            StorageLocation::DATABASE,
            {
                EncryptionAlgorithm::AES_256_GCM,
                "KMS-CUSTOMER-001",
                1,
                true
            },
            true
        };

        StorageResource insecureBackup{
            "BACKUP-001",
            Classification::RESTRICTED,
            StorageLocation::BACKUP,
            {
                EncryptionAlgorithm::NONE,
                "",
                0,
                false
            },
            false
        };

        StorageResource retiredKeyStorage{
            "ARCHIVE-001",
            Classification::CONFIDENTIAL,
            StorageLocation::OBJECT_STORAGE,
            {
                EncryptionAlgorithm::AES_256_GCM,
                "KMS-OLD-002",
                1,
                true
            },
            true
        };

        TransportSession secureSession{
            "SESSION-001",
            TLSVersion::TLS_1_3,
            true,
            true,
            true,
            true
        };

        TransportSession insecureSession{
            "SESSION-002",
            TLSVersion::TLS_1_1,
            false,
            false,
            false,
            false
        };

        std::cout << "\n1. Secure database evaluation";

        const auto databaseDecision = engine.assessStorage(
            secureDatabase,
            AccessRole::DATA_OWNER
        );

        printDecision("Database assessment", databaseDecision);

        std::cout << "\n2. Insecure backup evaluation";

        const auto backupDecision = engine.assessStorage(
            insecureBackup,
            AccessRole::DATA_OWNER
        );

        printDecision("Backup assessment", backupDecision);

        std::cout << "\n3. Retired encryption key evaluation";

        const auto retiredDecision = engine.assessStorage(
            retiredKeyStorage,
            AccessRole::DATA_OWNER
        );

        printDecision("Retired key assessment", retiredDecision);

        std::cout << "\n4. Secure transport evaluation";

        const auto transportDecision = engine.assessTransport(
            secureSession,
            AccessRole::DATA_OWNER
        );

        printDecision("TLS assessment", transportDecision);

        std::cout << "\n5. Insecure transport evaluation";

        const auto weakTransportDecision = engine.assessTransport(
            insecureSession,
            AccessRole::DATA_OWNER
        );

        printDecision(
            "Weak TLS assessment",
            weakTransportDecision
        );

        std::cout << "\n6. Combined data processing decision";

        bool secure = engine.canProcessSensitiveData(
            secureDatabase,
            secureSession,
            AccessRole::DATA_OWNER
        );

        std::cout
            << "Sensitive data processing: "
            << (secure ? "PERMITTED" : "REJECTED")
            << '\n';

        std::cout << "\n7. Access control";

        try {
            engine.authorizeOperation(
                AccessRole::APPLICATION,
                "decrypt",
                "CUSTOMER-DB-001"
            );
        } catch (const SecurityException& exception) {
            std::cout << "\nAuthorization rejected: "
                      << exception.what() << '\n';
        }

        std::cout << "\n8. Key compromise management";

        registry.changeState(
            "KMS-CUSTOMER-001",
            KeyState::COMPROMISED
        );

        std::cout
            << "Compromised key usable: "
            << (registry.isUsable("KMS-CUSTOMER-001") ? "YES" : "NO")
            << '\n';

        std::cout << "\n9. Audit log\n";

        audit.print();

        std::cout
            << "\nDenied operations: "
            << audit.countFailures()
            << '\n';

        std::cout << "\n10. Validation assertions\n";

        if (!databaseDecision.permitted ||
            !transportDecision.permitted ||
            backupDecision.permitted ||
            retiredDecision.permitted ||
            weakTransportDecision.permitted ||
            secure) {
            throw SecurityException(
                "Governance validation failed."
            );
        }

        if (registry.size() != 3) {
            throw SecurityException(
                "Key registry validation failed."
            );
        }

        std::cout << "All governance assertions passed.\n";

    } catch (const std::exception& exception) {
        std::cerr
            << "SECURITY ENGINE FAILURE: "
            << exception.what()
            << '\n';

        return 1;
    }

    return 0;
}
