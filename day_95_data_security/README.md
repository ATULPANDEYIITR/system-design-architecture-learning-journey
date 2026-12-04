# Data Security: Encryption at Rest and Encryption in Transit

## 1. Introduction

Data security protects information against unauthorized access, disclosure, modification, and destruction.

Encryption is a fundamental security control that converts readable information into ciphertext using cryptographic algorithms and keys.

Two important applications are:

- **Encryption at rest:** Protects information stored on persistent storage.
- **Encryption in transit:** Protects information while it travels between applications, systems, databases, and networks.

Both controls are necessary because protecting stored information does not automatically protect network communications. Similarly, using encrypted network connections does not protect files or databases after information has been stored.

The five implementations demonstrate cryptographic operations, security policy enforcement, key management, access control, transport configuration, and auditing.

## 2. Core Encryption Concepts

### 2.1 Plaintext and ciphertext

Plaintext is the original readable information.

Ciphertext is the encrypted representation produced by an encryption algorithm.

The principal encryption operations are:

- Encryption: Converts plaintext into ciphertext.
- Decryption: Recovers plaintext using the appropriate key.
- Key generation: Creates cryptographic key material.
- Key derivation: Produces cryptographic keys from an input secret and derivation parameters.
- Authentication: Verifies that encrypted information has not been modified.
- Integrity verification: Detects unauthorized changes.

### 2.2 Symmetric encryption

Symmetric encryption uses the same secret key for encryption and decryption.

AES is a widely used symmetric encryption algorithm.

AES supports key lengths of:

| Key length | Security designation |
|---|---|
| 128 bits | AES-128 |
| 192 bits | AES-192 |
| 256 bits | AES-256 |

AES-256-GCM is used in the JavaScript and Java implementations.

GCM is an authenticated encryption mode. It provides confidentiality and integrity verification through an authentication tag.

### 2.3 Authenticated encryption

Encryption alone does not necessarily detect unauthorized modification.

Authenticated Encryption with Associated Data (AEAD) combines confidentiality and integrity protection.

AES-GCM supports:

- Encryption of plaintext.
- Authentication of ciphertext.
- Verification of an authentication tag.
- Authentication of additional associated data.

Associated data is authenticated but is not encrypted.

Examples include:

- Record identifiers.
- Data classification.
- Key version.
- Tenant identifiers.

A decryption operation must reject a record when authentication fails.

### 2.4 Encryption keys

An encryption key is the secret material used by a cryptographic algorithm.

Key management includes:

- Secure key generation.
- Key storage.
- Key distribution.
- Key activation.
- Key rotation.
- Key retirement.
- Key revocation.
- Key destruction.

Encryption security depends on the protection of the key as well as the strength of the algorithm.

A secure system should not store production encryption keys alongside the ciphertext they protect.

## 3. Encryption at Rest

Encryption at rest protects information stored on persistent media.

Typical storage locations include:

- Relational databases.
- File systems.
- Cloud object storage.
- Database backups.
- Archived records.
- Virtual machine disks.
- Storage volumes.

### 3.1 Application-level encryption

Application-level encryption occurs before information is written to the database.

The application encrypts sensitive fields and stores ciphertext.

A simplified workflow is:

Plaintext  
→ Data classification  
→ Key selection  
→ Encryption  
→ Ciphertext storage  
→ Authorized retrieval  
→ Authentication verification  
→ Decryption

Application-level encryption is useful when database administrators or infrastructure operators should not automatically have access to sensitive plaintext.

The application must protect the keys separately.

### 3.2 Database-level encryption

Database-level encryption protects database records or storage through database-supported cryptographic functionality.

The PostgreSQL implementation demonstrates encrypted record storage using `pgcrypto`.

Its encryption function uses AES-256-CBC through PostgreSQL's PGP encryption interface.

This implementation is intentionally distinct from the AES-256-GCM implementations in JavaScript and Java.

AES-CBC does not independently provide authenticated encryption. Production systems should use authenticated encryption or a correctly designed encrypt-then-MAC construction.

### 3.3 Full-disk and volume encryption

Full-disk encryption protects storage devices or volumes.

It is useful when:

- Physical devices are lost.
- Storage media are stolen.
- Disks are removed from a server.
- Decommissioned hardware contains sensitive information.

Full-disk encryption does not necessarily protect information from an attacker who already has authorized access to an unlocked system.

### 3.4 Backup encryption

Backups frequently contain complete copies of sensitive information.

Consequently, backup protection must be treated as an independent security requirement.

A backup security policy should verify:

- Encryption before storage.
- Separate key management.
- Access restrictions.
- Backup integrity.
- Retention requirements.
- Secure deletion.
- Recovery procedures.

Encrypting the primary database while leaving its backups unencrypted creates an avoidable exposure.

## 4. Encryption in Transit

Encryption in transit protects information exchanged between communicating systems.

Common communication paths include:

- Browser to web server.
- Mobile application to API.
- Application to database.
- Microservice to microservice.
- Cloud application to external service.
- Remote employee to enterprise network.

### 4.1 TLS

Transport Layer Security (TLS) provides cryptographic protection for network communications.

TLS supports:

- Server authentication.
- Optional client authentication.
- Encryption.
- Message integrity.
- Negotiation of cryptographic parameters.

TLS 1.2 and TLS 1.3 are the minimum acceptable protocol generations used in the implementations.

Older protocol versions should be disabled.

### 4.2 TLS handshake

A simplified TLS handshake involves:

1. Client initiates a connection.
2. Client and server negotiate protocol parameters.
3. Server presents its certificate.
4. Client validates the certificate chain.
5. Client verifies the server hostname.
6. Cryptographic session parameters are established.
7. Encrypted application communication begins.

Certificate validation and hostname verification are separate checks.

A certificate may be issued by a trusted authority but still be invalid for the hostname being accessed.

Both checks are necessary.

### 4.3 Digital certificates

A digital certificate binds an identity to a public key.

Certificates support server authentication and help prevent impersonation.

Certificate management includes:

- Certificate issuance.
- Certificate validation.
- Expiration monitoring.
- Renewal.
- Revocation.
- Private-key protection.

An application should reject invalid certificates rather than silently accepting an untrusted connection.

### 4.4 Forward secrecy

Forward secrecy limits the impact of a compromised long-term private key.

When supported ephemeral key exchange is used, previously established session keys cannot ordinarily be reconstructed merely from later compromise of the server's long-term private key.

Modern TLS configurations should use cipher suites and key exchange mechanisms that support forward secrecy.

## 5. Encryption at Rest and Encryption in Transit Compared

| Characteristic | At rest | In transit |
|---|---|---|
| Protection target | Stored information | Network communication |
| Primary mechanism | Data encryption | TLS |
| Typical algorithms | AES-GCM | TLS with authenticated encryption |
| Key management | Storage encryption keys | Certificates and session keys |
| Main threat | Storage disclosure | Network interception |
| Integrity | Authenticated encryption | TLS record authentication |
| Common failure | Exposed encryption keys | Invalid certificates |
| Operational concern | Rotation and recovery | Certificate renewal and protocol configuration |

Neither mechanism replaces the other.

A complete data security architecture protects information throughout its lifecycle.

## 6. Cryptographic Key Management

### 6.1 Key lifecycle

The key lifecycle includes:

Key generation  
→ Secure distribution  
→ Activation  
→ Usage monitoring  
→ Rotation  
→ Retirement  
→ Revocation or destruction

A key should have an identifiable version.

Encrypted records should retain sufficient metadata to identify the correct key version during decryption.

### 6.2 Key rotation

Key rotation replaces an existing encryption key with a new key.

A typical rotation workflow is:

1. Generate a new key.
2. Assign a new version.
3. Activate the new key.
4. Encrypt new records using the new key.
5. Re-encrypt existing records when required.
6. Verify successful migration.
7. Retire the previous key when no longer required.

Retiring a key immediately after generating a replacement can make older encrypted records inaccessible.

Key retirement and key destruction are therefore different operations.

### 6.3 Key compromise

When a key is compromised, the organization should:

- Revoke or disable the compromised key.
- Investigate potentially exposed records.
- Identify affected systems.
- Generate replacement keys.
- Re-encrypt affected information where necessary.
- Review access logs.
- Document the incident.

The security response must also consider whether an attacker accessed plaintext before encryption or after decryption.

### 6.4 Key derivation

Key derivation transforms an input secret into cryptographic key material.

The implementations demonstrate different approaches:

| Implementation | Key derivation |
|---|---|
| Python | scrypt |
| JavaScript | scrypt |
| Java | PBKDF2-HMAC-SHA256 |
| C++ | Key lifecycle policy model |
| PostgreSQL | Demonstration key material |

scrypt and PBKDF2 are password-based key derivation functions.

Production applications should use a secure key-generation or KMS workflow instead of treating ordinary application passwords as permanent encryption keys.

## 7. Security Architecture and Access Control

Encryption is one component of a broader security architecture.

The implementations use role-based access control.

| Role | Responsibilities |
|---|---|
| DATA_OWNER | Authorized data operations |
| SECURITY_ADMIN | Key management and privileged operations |
| APPLICATION | Restricted application operations |
| AUDITOR | Security event inspection |

The principle of least privilege requires that each role receive only the permissions necessary for its responsibilities.

An application that can encrypt information does not automatically require permission to decrypt every record.

Similarly, an auditor may need access to audit records without access to encryption key material.

### 7.1 Separation of duties

Security-sensitive responsibilities should be separated.

Examples include:

- Application development versus key administration.
- Data ownership versus infrastructure administration.
- Security operations versus compliance auditing.
- Key rotation versus independent verification.

This reduces the impact of a compromised account or an unauthorized administrative action.

## 8. Python Implementation

**Source file:** Python script

The Python program models data protection through standard-library components.

### Implemented mechanisms

- `Classification` defines information sensitivity.
- `SecurityPolicy` specifies minimum security requirements.
- `KeyManager` maintains versioned secrets.
- `EducationalAuthenticatedCipher` demonstrates authenticated encryption concepts.
- `AccessController` evaluates role permissions.
- `AuditLogger` records security events.
- `DataSecurityManager` performs encryption and decryption workflows.
- `TransportSecurity` configures TLS certificate validation.
- `SecureFileStore` writes encrypted records to protected files.

### Important cryptographic limitation

Python's standard library does not provide a general-purpose AES-GCM encryption interface.

The Python example therefore uses an educational HMAC-based encrypt-then-MAC construction with scrypt-derived keys.

It is deliberately not presented as production cryptography.

Production implementations should replace this construction with a vetted AES-256-GCM or ChaCha20-Poly1305 library.

### Failure handling

The program handles:

- Invalid record identifiers.
- Missing encryption keys.
- Invalid passwords.
- Unauthorized decryption.
- Modified ciphertext.
- Invalid TLS versions.
- Unsafe file paths.
- Key rotation failures.

Automated tests verify encryption recovery, integrity detection, authorization, key rotation, and TLS configuration.

## 9. JavaScript Implementation

**Source file:** JavaScript file

The JavaScript implementation uses Node.js cryptographic capabilities.

### Implemented mechanisms

- AES-256-GCM encryption.
- scrypt-based key derivation.
- Random nonce generation.
- Authentication tag verification.
- Asynchronous key derivation.
- Event-driven auditing.
- Role-based access control.
- TLS configuration validation.
- Asynchronous encrypted file storage.
- Centralized security policy evaluation.

### Engineering decisions

JavaScript uses `Map` for key-version management and `Set` for permissions.

The `EventEmitter` class provides an event-driven audit mechanism.

Asynchronous key derivation prevents the encryption workflow from requiring synchronous execution of the expensive derivation operation.

The file store uses restrictive file permissions and exclusive file creation.

Each encryption operation generates a fresh 96-bit GCM nonce.

A nonce must never be reused with the same AES-GCM key.

The implementation authenticates record metadata through additional associated data.

Consequently, changing the record identifier, classification, or key version causes authentication to fail.

## 10. C++17 Implementation

**Source file:** C++17 program

The C++ program implements a security governance engine rather than a cryptographic library.

Its purpose is to evaluate whether storage resources and network sessions satisfy organizational security requirements.

### Main domain types

| Type | Responsibility |
|---|---|
| `StorageResource` | Represents protected storage |
| `TransportSession` | Represents a network connection |
| `EncryptionMetadata` | Represents encryption configuration |
| `EncryptionKey` | Represents key lifecycle information |
| `SecurityPolicy` | Defines mandatory security controls |
| `SecurityDecision` | Contains the policy decision |
| `KeyRegistry` | Tracks encryption key states |
| `AccessController` | Evaluates permissions |
| `AuditLog` | Records governance operations |
| `GovernanceEngine` | Evaluates compliance |

### Storage evaluation

The engine checks:

- Encryption algorithm.
- Key identifier.
- Key version.
- Key lifecycle state.
- Authenticated encryption.
- Backup encryption.

### Transport evaluation

The engine checks:

- Minimum TLS version.
- Certificate validity.
- Hostname verification.
- Cipher suite strength.
- Forward secrecy.

### Policy decisions

The governance engine returns a decision and a collection of violations.

This approach allows an organization to distinguish between a technically configured encryption mechanism and a resource that actually satisfies its security requirements.

The C++ program does not perform AES encryption or TLS handshakes. Its responsibility is security policy evaluation.

## 11. Java 17 Implementation

**Source file:** Java 17 program

The Java implementation models an enterprise data protection service.

It uses Java Cryptography Architecture (JCA) for AES-256-GCM encryption.

### Enterprise components

- `SecurityPolicy`: Defines enterprise requirements.
- `KeyManagementService`: Manages versioned cryptographic keys.
- `EncryptionService`: Encrypts and decrypts records.
- `AccessControlService`: Enforces role permissions.
- `TransportSecurityService`: Configures TLS requirements.
- `GovernanceService`: Evaluates storage and transport compliance.
- `AuditService`: Records security events.

### Immutable domain models

Java records represent:

- `SecurityPolicy`
- `KeyMetadata`
- `EncryptedRecord`
- `AuditEvent`
- `TransportConfiguration`

Immutable records reduce accidental modification of security metadata during processing.

### JCA encryption workflow

The Java encryption service uses:

- `Cipher.getInstance("AES/GCM/NoPadding")`
- `SecretKeySpec`
- `GCMParameterSpec`
- `SecureRandom`

The authentication tag is stored separately from the ciphertext in the demonstration record.

During decryption, the ciphertext and authentication tag are reconstructed before invoking the GCM decryption operation.

An invalid authentication tag causes decryption to fail.

### TLS configuration

The Java implementation creates an SSL context and configures:

- TLS 1.2 and TLS 1.3 protocols.
- HTTPS endpoint identification.
- Certificate validation through the configured trust manager.

The demonstration validates transport policy configuration. It does not establish a live network connection.

## 12. PostgreSQL Implementation

**Source file:** PostgreSQL SQL script

The PostgreSQL implementation models data protection as a relational security workflow.

It uses the `data_security` schema to separate security-related database objects.

### Database entities

| Table | Purpose |
|---|---|
| `security_users` | Organizational identities and roles |
| `encryption_keys` | Key versions and lifecycle states |
| `protected_assets` | Classified data assets |
| `protected_records` | Encrypted record metadata and ciphertext |
| `encrypted_backups` | Backup encryption tracking |
| `transport_sessions` | Network transport security information |
| `security_policies` | Enterprise security requirements |
| `security_audit` | Security event records |

### Relational relationships

The principal relationships are:

- A user can own multiple data assets.
- An asset can contain multiple protected records.
- A key can protect multiple records.
- An asset can have multiple backups.
- A transport session can generate security audit events.
- A policy defines requirements used by evaluation functions.

### Database integrity

The SQL implementation uses:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- Enumerated types.
- Indexes.
- Views.
- Stored functions.
- Stored procedures.
- Transactions.

The constraints reject invalid encryption metadata and inconsistent backup configurations.

### PostgreSQL encryption

The SQL encryption function uses `pgcrypto`.

The example encrypts customer data through `pgp_sym_encrypt`.

The corresponding decryption function uses `pgp_sym_decrypt`.

The demonstration uses AES-256-CBC rather than authenticated AES-GCM. Its purpose is to demonstrate PostgreSQL encryption operations and relational workflow management, not to establish a production authenticated-encryption architecture.

### Transport security

PostgreSQL records transport session attributes and evaluates them against configured policies.

The `pg_stat_ssl` view provides information about the current database connection.

Server-side TLS enforcement must be configured separately through PostgreSQL configuration, certificate management, and database access controls.

### Reporting

The SQL script includes:

- Encryption compliance reports.
- Backup compliance reports.
- Key lifecycle reports.
- Transport session evaluation.
- Security event aggregation.
- Detection of retired and compromised keys.
- Transactional key rotation.

## 13. Security Policy Evaluation

A data protection system should evaluate both storage and communication requirements.

A combined security decision can be represented as:

\[
\text{Permitted} =
S \land T \land A
\]

Where:

- \(S\) = Storage encryption requirements satisfied.
- \(T\) = Transport security requirements satisfied.
- \(A\) = Access authorization satisfied.

A more complete evaluation includes backup security, key lifecycle state, integrity verification, and organizational compliance.

For example:

| Condition | Result |
|---|---|
| Encrypted database, valid key, verified TLS | Permitted |
| Unencrypted database, verified TLS | Rejected |
| Encrypted database, invalid certificate | Rejected |
| Encrypted database, compromised key | Rejected |
| Encrypted database, unauthorized user | Rejected |
| Encrypted database, unencrypted mandatory backup | Rejected by backup policy |

The decision should include the reasons for rejection rather than returning only a Boolean value.

## 14. Common Security Failures

| Failure | Security consequence | Required control |
|---|---|---|
| Weak encryption key | Reduced cryptographic protection | Strong key generation |
| Exposed key material | Unauthorized decryption | KMS or HSM |
| Reused GCM nonce | Compromised encryption security | Unique nonce generation |
| Invalid certificate | Server impersonation risk | Certificate verification |
| Disabled hostname checking | Connection to unintended server | Hostname verification |
| Outdated TLS | Weak transport protection | Protocol restrictions |
| Unencrypted backups | Information disclosure | Backup encryption |
| Retired key unavailable | Data recovery failure | Controlled key retention |
| Compromised key remains active | Continued unauthorized access | Key revocation |
| Excessive permissions | Unauthorized data access | Least privilege |
| Missing audit events | Limited incident investigation | Centralized auditing |

## 15. Performance Considerations

Encryption introduces computational and operational costs.

### Encryption performance

AES-GCM can use hardware acceleration on supported processors.

Performance depends on:

- Data size.
- CPU capabilities.
- Cryptographic implementation.
- Key management operations.
- Nonce generation.
- Authentication overhead.

### Key derivation performance

Password-based key derivation functions are deliberately computationally expensive.

They should not be unnecessarily executed for every record when an appropriately managed data-encryption-key architecture is available.

### Database performance

Encrypted database fields may limit:

- Direct text searches.
- Sorting.
- Range comparisons.
- Index-based filtering.
- Aggregation over encrypted values.

Applications should retain only the metadata required for authorized querying.

### Network performance

TLS introduces handshake and cryptographic processing overhead.

Connection reuse and secure session management can reduce unnecessary handshake operations.

Performance improvements must not weaken certificate verification or encryption requirements.

## 16. Production Security Considerations

The demonstrations provide executable learning implementations, but production environments require additional controls.

### Key management

- Use a managed KMS or HSM.
- Keep key material separate from encrypted data.
- Restrict key-management permissions.
- Maintain versioned keys.
- Define recovery procedures.
- Monitor key access.
- Rotate and revoke keys through controlled workflows.

### Encryption implementation

- Prefer AES-256-GCM or ChaCha20-Poly1305.
- Use cryptographically secure random number generation.
- Never reuse an AEAD nonce with the same key.
- Authenticate relevant metadata.
- Reject failed authentication.
- Avoid custom cryptographic algorithms.

### Network protection

- Enforce TLS 1.2 or TLS 1.3.
- Prefer TLS 1.3 where supported.
- Validate certificate chains.
- Verify server hostnames.
- Disable obsolete protocols.
- Use secure cipher suites.
- Protect private keys.
- Monitor certificate expiration.

### Database security

- Restrict access to encrypted data.
- Protect key material independently.
- Use parameterized queries.
- Apply least privilege.
- Enable database auditing.
- Encrypt backups.
- Restrict administrative access.
- Test restoration procedures.

### Incident response

A security incident involving encryption requires investigation of both data and key exposure.

The organization should determine whether the incident affected:

- Stored ciphertext.
- Encryption keys.
- Application credentials.
- TLS certificates.
- Active communication sessions.
- Backups.
- Previously decrypted information.

Encryption does not eliminate the need for monitoring, access control, incident response, or secure application design.

## 17. Implementation Comparison

| Language | Primary engineering perspective | Main mechanisms |
|---|---|---|
| Python | Repository-style security workflow simulation | scrypt, HMAC, access control, TLS context |
| JavaScript | Application-level cryptographic service | AES-256-GCM, asynchronous scrypt, events |
| C++17 | Security governance engine | Key registry, policy evaluation, transport validation |
| Java 17 | Enterprise cryptographic service | JCA, AES-GCM, immutable records, role management |
| PostgreSQL | Relational security workflow | pgcrypto, constraints, functions, procedures, reporting |

Each implementation addresses a different engineering responsibility.

The cryptographic applications protect information, while the governance engine evaluates compliance and the database models organizational security operations.

## 18. Complexity and Operational Trade-offs

| Mechanism | Main computational consideration |
|---|---|
| AES-GCM encryption | Linear in plaintext size |
| AES-GCM decryption | Linear in ciphertext size |
| HMAC verification | Linear in authenticated data size |
| scrypt key derivation | Memory-intensive and computationally expensive |
| PBKDF2 | Depends on iteration count |
| Key lookup using a hash map | Average constant-time lookup |
| Relational key lookup | Depends on indexed database access |
| Audit aggregation | Depends on event volume and indexing |
| TLS handshake | Cryptographic negotiation and certificate verification |

The appropriate design depends on data sensitivity, throughput, regulatory requirements, infrastructure, and key-management capabilities.

## 19. Technical Limitations

The five implementations intentionally have different scopes.

1. Python demonstrates security workflows using standard-library primitives. Its educational encryption construction must not be used for production data.
2. JavaScript performs actual AES-256-GCM encryption but uses an in-memory demonstration key manager.
3. C++17 evaluates security policies without performing cryptographic encryption.
4. Java 17 performs AES-256-GCM encryption using JCA and demonstrates TLS configuration without establishing a live connection.
5. PostgreSQL demonstrates relational encryption and governance using `pgcrypto`. Its sample key storage and AES-CBC workflow are educational and require redesign for production.

A complete enterprise implementation must integrate cryptographic libraries, external key management, network security configuration, operational monitoring, and tested recovery processes.

## 20. Final Security Model

The complete data protection lifecycle can be represented as:

Data creation  
→ Classification  
→ Access authorization  
→ Encryption key selection  
→ Encryption at rest  
→ Secure storage  
→ TLS-protected communication  
→ Certificate verification  
→ Authorized retrieval  
→ Integrity verification  
→ Decryption  
→ Security auditing  
→ Key rotation and retirement

The central security requirement is continuous protection of sensitive information across storage, communication, processing, backup, and recovery operations.
