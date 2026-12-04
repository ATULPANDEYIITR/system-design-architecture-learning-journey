-- ============================================================
-- DATA SECURITY: ENCRYPTION AT REST AND ENCRYPTION IN TRANSIT
-- PostgreSQL 15+
--
-- Demonstrates:
-- 1. Data classification
-- 2. AES-based authenticated encryption through pgcrypto
-- 3. Key version management
-- 4. Encryption-at-rest metadata
-- 5. Encrypted backups
-- 6. TLS connection requirements
-- 7. Certificate verification metadata
-- 8. Role-based access control
-- 9. Security audit records
-- 10. Encryption policy evaluation
-- 11. Key rotation workflow
-- 12. Database integrity enforcement
--
-- REQUIREMENT:
-- The pgcrypto extension must be available.
--
-- IMPORTANT:
-- This educational database stores demonstration key material
-- in a restricted table. Production systems must use a KMS/HSM,
-- externalize secrets, and avoid storing plaintext keys in SQL.
--
-- TLS configuration itself must be enforced by PostgreSQL server
-- configuration and connection controls, not merely by metadata.
-- ============================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA IF NOT EXISTS data_security;

SET search_path TO data_security, public;

-- ------------------------------------------------------------
-- 1. ENUMERATED DOMAIN TYPES
-- ------------------------------------------------------------

CREATE TYPE data_classification AS ENUM (
    'PUBLIC',
    'INTERNAL',
    'CONFIDENTIAL',
    'RESTRICTED'
);

CREATE TYPE encryption_algorithm AS ENUM (
    'AES-256-GCM',
    'AES-256-CBC',
    'NONE'
);

CREATE TYPE encryption_key_status AS ENUM (
    'ACTIVE',
    'RETIRED',
    'REVOKED',
    'COMPROMISED'
);

CREATE TYPE security_operation AS ENUM (
    'ENCRYPT',
    'DECRYPT',
    'KEY_ROTATION',
    'TLS_VALIDATION',
    'ACCESS'
);

CREATE TYPE security_outcome AS ENUM (
    'SUCCESS',
    'FAILURE',
    'DENIED'
);

-- ------------------------------------------------------------
-- 2. ORGANIZATIONAL USERS AND ROLES
-- ------------------------------------------------------------

CREATE TABLE security_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(100) NOT NULL UNIQUE,
    role_name VARCHAR(40) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_username
        CHECK (length(username) >= 3),

    CONSTRAINT valid_role
        CHECK (
            role_name IN (
                'DATA_OWNER',
                'SECURITY_ADMIN',
                'APPLICATION',
                'AUDITOR'
            )
        )
);

INSERT INTO security_users (username, role_name)
VALUES
    ('security_admin', 'SECURITY_ADMIN'),
    ('data_owner', 'DATA_OWNER'),
    ('application_service', 'APPLICATION'),
    ('compliance_auditor', 'AUDITOR');

-- ------------------------------------------------------------
-- 3. KEY MANAGEMENT
-- ------------------------------------------------------------

CREATE TABLE encryption_keys (
    key_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    key_name VARCHAR(100) NOT NULL,

    key_version INTEGER NOT NULL,

    algorithm encryption_algorithm NOT NULL,

    key_status encryption_key_status NOT NULL DEFAULT 'ACTIVE',

    key_material BYTEA,

    created_by BIGINT REFERENCES security_users(user_id),

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    activated_at TIMESTAMPTZ,

    retired_at TIMESTAMPTZ,

    CONSTRAINT unique_key_version
        UNIQUE (key_name, key_version),

    CONSTRAINT valid_key_version
        CHECK (key_version > 0),

    CONSTRAINT valid_key_material
        CHECK (
            key_status IN ('REVOKED', 'COMPROMISED')
            OR key_material IS NOT NULL
        ),

    CONSTRAINT valid_algorithm
        CHECK (algorithm <> 'NONE')
);

CREATE INDEX idx_encryption_keys_status
ON encryption_keys(key_status);

CREATE INDEX idx_encryption_keys_name_version
ON encryption_keys(key_name, key_version DESC);

-- ------------------------------------------------------------
-- 4. DATA ASSETS
-- ------------------------------------------------------------

CREATE TABLE protected_assets (
    asset_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    asset_name VARCHAR(150) NOT NULL UNIQUE,

    classification data_classification NOT NULL,

    owner_id BIGINT REFERENCES security_users(user_id),

    storage_location VARCHAR(40) NOT NULL,

    encryption_required BOOLEAN NOT NULL DEFAULT TRUE,

    backup_encryption_required BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_storage_location
        CHECK (
            storage_location IN (
                'DATABASE',
                'FILE_SYSTEM',
                'OBJECT_STORAGE',
                'BACKUP'
            )
        )
);

INSERT INTO protected_assets (
    asset_name,
    classification,
    owner_id,
    storage_location
)
SELECT
    'CUSTOMER_DATABASE',
    'CONFIDENTIAL',
    user_id,
    'DATABASE'
FROM security_users
WHERE username = 'data_owner';

INSERT INTO protected_assets (
    asset_name,
    classification,
    owner_id,
    storage_location
)
SELECT
    'SECURITY_AUDIT_BACKUP',
    'RESTRICTED',
    user_id,
    'BACKUP'
FROM security_users
WHERE username = 'security_admin';

-- ------------------------------------------------------------
-- 5. ENCRYPTED RECORDS
-- ------------------------------------------------------------

CREATE TABLE protected_records (
    record_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    asset_id BIGINT NOT NULL REFERENCES protected_assets(asset_id),

    key_id BIGINT REFERENCES encryption_keys(key_id),

    record_reference VARCHAR(120) NOT NULL UNIQUE,

    classification data_classification NOT NULL,

    algorithm encryption_algorithm NOT NULL,

    encrypted_payload BYTEA NOT NULL,

    nonce BYTEA,

    authentication_tag BYTEA,

    is_encrypted BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_encrypted_payload
        CHECK (octet_length(encrypted_payload) > 0),

    CONSTRAINT encryption_metadata_consistent
        CHECK (
            (
                algorithm = 'AES-256-GCM'
                AND nonce IS NOT NULL
                AND authentication_tag IS NOT NULL
                AND octet_length(nonce) = 12
                AND octet_length(authentication_tag) = 16
                AND is_encrypted = TRUE
                AND key_id IS NOT NULL
            )
            OR
            (
                algorithm = 'AES-256-CBC'
                AND is_encrypted = TRUE
                AND key_id IS NOT NULL
            )
            OR
            (
                algorithm = 'NONE'
                AND is_encrypted = FALSE
            )
        )
);

CREATE INDEX idx_protected_records_asset
ON protected_records(asset_id);

CREATE INDEX idx_protected_records_key
ON protected_records(key_id);

CREATE INDEX idx_protected_records_classification
ON protected_records(classification);

-- ------------------------------------------------------------
-- 6. ENCRYPTED BACKUP REGISTRY
-- ------------------------------------------------------------

CREATE TABLE encrypted_backups (
    backup_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    asset_id BIGINT NOT NULL REFERENCES protected_assets(asset_id),

    key_id BIGINT REFERENCES encryption_keys(key_id),

    backup_reference VARCHAR(150) NOT NULL UNIQUE,

    algorithm encryption_algorithm NOT NULL,

    encrypted BOOLEAN NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT encrypted_backup_requires_key
        CHECK (
            (encrypted = TRUE AND key_id IS NOT NULL
             AND algorithm <> 'NONE')
            OR
            (encrypted = FALSE AND algorithm = 'NONE')
        )
);

-- ------------------------------------------------------------
-- 7. TRANSPORT SECURITY
-- ------------------------------------------------------------

CREATE TABLE transport_sessions (
    session_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_name VARCHAR(120) NOT NULL,

    username VARCHAR(100) NOT NULL,

    client_address INET,

    tls_enabled BOOLEAN NOT NULL,

    tls_version VARCHAR(20),

    cipher_suite VARCHAR(150),

    certificate_verified BOOLEAN NOT NULL DEFAULT FALSE,

    hostname_verified BOOLEAN NOT NULL DEFAULT FALSE,

    forward_secrecy BOOLEAN NOT NULL DEFAULT FALSE,

    connected_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    disconnected_at TIMESTAMPTZ,

    CONSTRAINT valid_tls_version
        CHECK (
            tls_version IS NULL
            OR tls_version IN (
                'TLSv1.2',
                'TLSv1.3'
            )
        ),

    CONSTRAINT valid_session_state
        CHECK (
            disconnected_at IS NULL
            OR disconnected_at >= connected_at
        )
);

CREATE INDEX idx_transport_sessions_connected
ON transport_sessions(connected_at DESC);

CREATE INDEX idx_transport_sessions_tls
ON transport_sessions(tls_enabled, tls_version);

-- ------------------------------------------------------------
-- 8. SECURITY POLICIES
-- ------------------------------------------------------------

CREATE TABLE security_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(120) NOT NULL UNIQUE,

    minimum_tls_version VARCHAR(20) NOT NULL DEFAULT 'TLSv1.2',

    require_encryption_at_rest BOOLEAN NOT NULL DEFAULT TRUE,

    require_encrypted_backups BOOLEAN NOT NULL DEFAULT TRUE,

    require_certificate_validation BOOLEAN NOT NULL DEFAULT TRUE,

    require_hostname_validation BOOLEAN NOT NULL DEFAULT TRUE,

    require_forward_secrecy BOOLEAN NOT NULL DEFAULT TRUE,

    required_approvals INTEGER NOT NULL DEFAULT 1,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_minimum_tls
        CHECK (
            minimum_tls_version IN ('TLSv1.2', 'TLSv1.3')
        ),

    CONSTRAINT valid_approval_count
        CHECK (required_approvals >= 0)
);

INSERT INTO security_policies (
    policy_name,
    minimum_tls_version,
    required_approvals
)
VALUES (
    'ENTERPRISE_DATA_PROTECTION',
    'TLSv1.2',
    1
);

-- ------------------------------------------------------------
-- 9. SECURITY AUDIT LOG
-- ------------------------------------------------------------

CREATE TABLE security_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    user_id BIGINT REFERENCES security_users(user_id),

    record_id BIGINT REFERENCES protected_records(record_id),

    session_id BIGINT REFERENCES transport_sessions(session_id),

    operation security_operation NOT NULL,

    outcome security_outcome NOT NULL,

    details JSONB NOT NULL DEFAULT '{}'::JSONB,

    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_security_audit_event_time
ON security_audit(event_time DESC);

CREATE INDEX idx_security_audit_operation
ON security_audit(operation, outcome);

CREATE INDEX idx_security_audit_details
ON security_audit USING GIN(details);

-- ------------------------------------------------------------
-- 10. DEMONSTRATION KEY MATERIAL
--
-- The SQL database stores a demonstration key. Do not use this
-- design as production key storage.
-- ------------------------------------------------------------

INSERT INTO encryption_keys (
    key_name,
    key_version,
    algorithm,
    key_status,
    key_material,
    created_by,
    activated_at
)
SELECT
    'CUSTOMER-DATA-KEY',
    1,
    'AES-256-GCM',
    'ACTIVE',
    gen_random_bytes(32),
    user_id,
    CURRENT_TIMESTAMP
FROM security_users
WHERE username = 'security_admin';

INSERT INTO encryption_keys (
    key_name,
    key_version,
    algorithm,
    key_status,
    key_material,
    created_by,
    retired_at
)
SELECT
    'ARCHIVE-DATA-KEY',
    1,
    'AES-256-GCM',
    'RETIRED',
    gen_random_bytes(32),
    user_id,
    CURRENT_TIMESTAMP
FROM security_users
WHERE username = 'security_admin';

-- ------------------------------------------------------------
-- 11. ENCRYPTION FUNCTION
--
-- pgcrypto encrypts records using AES-256-CBC with an internal
-- random IV and password-derived key.
--
-- This example does not implement authenticated AES-GCM.
-- For production authenticated encryption, use an external
-- application/KMS cryptographic implementation.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION encrypt_customer_record(
    p_record_reference TEXT,
    p_plaintext TEXT,
    p_key_id BIGINT
)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = data_security, public
AS $$
DECLARE
    v_asset_id BIGINT;
    v_key BYTEA;
    v_record_id BIGINT;
    v_user_id BIGINT;
BEGIN
    IF p_record_reference IS NULL
       OR p_record_reference !~ '^[A-Za-z0-9_-]{1,120}$'
    THEN
        RAISE EXCEPTION 'Invalid record reference';
    END IF;

    IF p_plaintext IS NULL OR length(p_plaintext) = 0 THEN
        RAISE EXCEPTION 'Plaintext cannot be empty';
    END IF;

    IF octet_length(p_plaintext) > 1048576 THEN
        RAISE EXCEPTION 'Plaintext exceeds 1 MB';
    END IF;

    SELECT asset_id
    INTO v_asset_id
    FROM protected_assets
    WHERE asset_name = 'CUSTOMER_DATABASE';

    IF v_asset_id IS NULL THEN
        RAISE EXCEPTION 'Customer asset not configured';
    END IF;

    SELECT key_material
    INTO v_key
    FROM encryption_keys
    WHERE key_id = p_key_id
      AND key_status = 'ACTIVE'
      AND algorithm = 'AES-256-GCM';

    IF v_key IS NULL OR octet_length(v_key) <> 32 THEN
        RAISE EXCEPTION 'Active 256-bit key not available';
    END IF;

    SELECT user_id
    INTO v_user_id
    FROM security_users
    WHERE username = session_user
       OR username = 'security_admin'
    ORDER BY CASE WHEN username = session_user THEN 0 ELSE 1 END
    LIMIT 1;

    INSERT INTO protected_records (
        asset_id,
        key_id,
        record_reference,
        classification,
        algorithm,
        encrypted_payload,
        nonce,
        authentication_tag,
        is_encrypted
    )
    VALUES (
        v_asset_id,
        p_key_id,
        p_record_reference,
        'CONFIDENTIAL',
        'AES-256-CBC',
        pgp_sym_encrypt(
            p_plaintext,
            encode(v_key, 'hex'),
            'cipher-algo=aes256, compress-algo=0'
        ),
        NULL,
        NULL,
        TRUE
    )
    RETURNING record_id INTO v_record_id;

    INSERT INTO security_audit (
        user_id,
        record_id,
        operation,
        outcome,
        details
    )
    VALUES (
        v_user_id,
        v_record_id,
        'ENCRYPT',
        'SUCCESS',
        jsonb_build_object(
            'algorithm', 'AES-256-CBC',
            'key_id', p_key_id,
            'classification', 'CONFIDENTIAL'
        )
    );

    RETURN v_record_id;
END;
$$;

-- ------------------------------------------------------------
-- 12. DECRYPTION FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION decrypt_customer_record(
    p_record_id BIGINT,
    p_key_id BIGINT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = data_security, public
AS $$
DECLARE
    v_ciphertext BYTEA;
    v_key BYTEA;
    v_result TEXT;
    v_user_id BIGINT;
BEGIN
    SELECT encrypted_payload
    INTO v_ciphertext
    FROM protected_records
    WHERE record_id = p_record_id
      AND key_id = p_key_id
      AND is_encrypted = TRUE
      AND algorithm = 'AES-256-CBC';

    IF v_ciphertext IS NULL THEN
        RAISE EXCEPTION 'Encrypted record not found';
    END IF;

    SELECT key_material
    INTO v_key
    FROM encryption_keys
    WHERE key_id = p_key_id
      AND key_status IN ('ACTIVE', 'RETIRED');

    IF v_key IS NULL THEN
        RAISE EXCEPTION 'Decryption key unavailable';
    END IF;

    v_result := pgp_sym_decrypt(
        v_ciphertext,
        encode(v_key, 'hex')
    );

    SELECT user_id
    INTO v_user_id
    FROM security_users
    WHERE username = session_user
    LIMIT 1;

    INSERT INTO security_audit (
        user_id,
        record_id,
        operation,
        outcome,
        details
    )
    VALUES (
        v_user_id,
        p_record_id,
        'DECRYPT',
        'SUCCESS',
        jsonb_build_object('key_id', p_key_id)
    );

    RETURN v_result;
END;
$$;

-- ------------------------------------------------------------
-- 13. KEY ROTATION PROCEDURE
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE rotate_encryption_key(
    p_key_name TEXT,
    p_admin_user BIGINT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = data_security, public
AS $$
DECLARE
    v_old_key_id BIGINT;
    v_next_version INTEGER;
    v_new_key_id BIGINT;
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM security_users
        WHERE user_id = p_admin_user
          AND role_name = 'SECURITY_ADMIN'
          AND active = TRUE
    ) THEN
        RAISE EXCEPTION 'Security administrator authorization required';
    END IF;

    PERFORM pg_advisory_xact_lock(
        hashtextextended(p_key_name, 0)
    );

    SELECT key_id, key_version + 1
    INTO v_old_key_id, v_next_version
    FROM encryption_keys
    WHERE key_name = p_key_name
      AND key_status = 'ACTIVE'
    ORDER BY key_version DESC
    LIMIT 1
    FOR UPDATE;

    IF v_next_version IS NULL THEN
        RAISE EXCEPTION 'No active key exists for rotation';
    END IF;

    INSERT INTO encryption_keys (
        key_name,
        key_version,
        algorithm,
        key_status,
        key_material,
        created_by,
        activated_at
    )
    VALUES (
        p_key_name,
        v_next_version,
        'AES-256-GCM',
        'ACTIVE',
        gen_random_bytes(32),
        p_admin_user,
        CURRENT_TIMESTAMP
    )
    RETURNING key_id INTO v_new_key_id;

    UPDATE encryption_keys
    SET
        key_status = 'RETIRED',
        retired_at = CURRENT_TIMESTAMP
    WHERE key_id = v_old_key_id;

    INSERT INTO security_audit (
        user_id,
        operation,
        outcome,
        details
    )
    VALUES (
        p_admin_user,
        'KEY_ROTATION',
        'SUCCESS',
        jsonb_build_object(
            'old_key_id', v_old_key_id,
            'new_key_id', v_new_key_id,
            'new_version', v_next_version
        )
    );
END;
$$;

-- ------------------------------------------------------------
-- 14. TRANSPORT SECURITY EVALUATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_transport_security(
    p_session_id BIGINT
)
RETURNS TABLE (
    session_identifier BIGINT,
    permitted BOOLEAN,
    violations TEXT[]
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_session transport_sessions%ROWTYPE;
    v_policy security_policies%ROWTYPE;
    v_violations TEXT[] := ARRAY[]::TEXT[];
BEGIN
    SELECT *
    INTO v_session
    FROM transport_sessions
    WHERE session_id = p_session_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Transport session not found';
    END IF;

    SELECT *
    INTO v_policy
    FROM security_policies
    WHERE enabled = TRUE
    ORDER BY policy_id
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active security policy';
    END IF;

    IF NOT v_session.tls_enabled THEN
        v_violations := array_append(
            v_violations,
            'TLS is disabled'
        );
    END IF;

    IF v_session.tls_version IS NULL OR
       (
           v_policy.minimum_tls_version = 'TLSv1.3'
           AND v_session.tls_version <> 'TLSv1.3'
       ) OR
       (
           v_policy.minimum_tls_version = 'TLSv1.2'
           AND v_session.tls_version NOT IN ('TLSv1.2', 'TLSv1.3')
       )
    THEN
        v_violations := array_append(
            v_violations,
            'TLS version is below policy minimum'
        );
    END IF;

    IF v_policy.require_certificate_validation
       AND NOT v_session.certificate_verified
    THEN
        v_violations := array_append(
            v_violations,
            'Certificate validation failed'
        );
    END IF;

    IF v_policy.require_hostname_validation
       AND NOT v_session.hostname_verified
    THEN
        v_violations := array_append(
            v_violations,
            'Hostname validation failed'
        );
    END IF;

    IF v_policy.require_forward_secrecy
       AND NOT v_session.forward_secrecy
    THEN
        v_violations := array_append(
            v_violations,
            'Forward secrecy missing'
        );
    END IF;

    session_identifier := p_session_id;
    permitted := cardinality(v_violations) = 0;
    violations := v_violations;

    RETURN NEXT;
END;
$$;

-- ------------------------------------------------------------
-- 15. STORAGE ENCRYPTION EVALUATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_storage_security()
RETURNS TABLE (
    protected_record BIGINT,
    classification_name TEXT,
    encryption_status TEXT,
    permitted BOOLEAN
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        r.record_id,
        r.classification::TEXT,
        CASE
            WHEN r.is_encrypted
                 AND r.key_id IS NOT NULL
                 AND k.key_status IN ('ACTIVE', 'RETIRED')
                THEN 'ENCRYPTED'
            ELSE 'NONCOMPLIANT'
        END,
        (
            r.is_encrypted
            AND r.key_id IS NOT NULL
            AND k.key_status IN ('ACTIVE', 'RETIRED')
        )
    FROM protected_records r
    LEFT JOIN encryption_keys k
        ON r.key_id = k.key_id;
$$;

-- ------------------------------------------------------------
-- 16. ENCRYPTION POLICY REPORT
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW encryption_compliance_report AS
SELECT
    a.asset_id,
    a.asset_name,
    a.classification,
    COUNT(r.record_id) AS total_records,
    COUNT(r.record_id) FILTER (
        WHERE r.is_encrypted
    ) AS encrypted_records,
    COUNT(r.record_id) FILTER (
        WHERE NOT r.is_encrypted
    ) AS plaintext_records,
    CASE
        WHEN a.encryption_required
             AND COUNT(r.record_id) FILTER (
                 WHERE NOT r.is_encrypted
             ) > 0
            THEN 'NON_COMPLIANT'
        WHEN a.encryption_required
             AND COUNT(r.record_id) = 0
            THEN 'NO_RECORDS'
        ELSE 'COMPLIANT'
    END AS compliance_status
FROM protected_assets a
LEFT JOIN protected_records r
    ON a.asset_id = r.asset_id
GROUP BY
    a.asset_id,
    a.asset_name,
    a.classification,
    a.encryption_required;

-- ------------------------------------------------------------
-- 17. BACKUP COMPLIANCE REPORT
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW backup_compliance_report AS
SELECT
    a.asset_name,
    COUNT(b.backup_id) AS total_backups,
    COUNT(b.backup_id) FILTER (
        WHERE b.encrypted
    ) AS encrypted_backups,
    COUNT(b.backup_id) FILTER (
        WHERE NOT b.encrypted
    ) AS unencrypted_backups,
    CASE
        WHEN a.backup_encryption_required
             AND COUNT(b.backup_id) FILTER (
                 WHERE NOT b.encrypted
             ) > 0
            THEN 'NON_COMPLIANT'
        ELSE 'COMPLIANT'
    END AS backup_status
FROM protected_assets a
LEFT JOIN encrypted_backups b
    ON a.asset_id = b.asset_id
GROUP BY
    a.asset_id,
    a.asset_name,
    a.backup_encryption_required;

-- ------------------------------------------------------------
-- 18. DEMONSTRATION ENCRYPTION
-- ------------------------------------------------------------

DO $$
DECLARE
    v_key_id BIGINT;
    v_record_id BIGINT;
BEGIN
    SELECT key_id
    INTO v_key_id
    FROM encryption_keys
    WHERE key_name = 'CUSTOMER-DATA-KEY'
      AND key_status = 'ACTIVE'
    LIMIT 1;

    v_record_id := encrypt_customer_record(
        'CUSTOMER-1001',
        '{"customer_id":1001,"account_balance":85000,"status":"ACTIVE"}',
        v_key_id
    );

    RAISE NOTICE 'Encrypted record created: %', v_record_id;
END;
$$;

-- ------------------------------------------------------------
-- 19. TRANSPORT SESSION EXAMPLES
-- ------------------------------------------------------------

INSERT INTO transport_sessions (
    application_name,
    username,
    client_address,
    tls_enabled,
    tls_version,
    cipher_suite,
    certificate_verified,
    hostname_verified,
    forward_secrecy
)
VALUES
(
    'Customer API',
    'application_service',
    '192.0.2.10',
    TRUE,
    'TLSv1.3',
    'TLS_AES_256_GCM_SHA384',
    TRUE,
    TRUE,
    TRUE
),
(
    'Legacy Integration',
    'application_service',
    '192.0.2.20',
    TRUE,
    'TLSv1.2',
    'TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384',
    FALSE,
    FALSE,
    TRUE
),
(
    'Unencrypted Legacy Service',
    'application_service',
    '192.0.2.30',
    FALSE,
    NULL,
    NULL,
    FALSE,
    FALSE,
    FALSE
);

-- ------------------------------------------------------------
-- 20. BACKUP EXAMPLES
-- ------------------------------------------------------------

INSERT INTO encrypted_backups (
    asset_id,
    key_id,
    backup_reference,
    algorithm,
    encrypted
)
SELECT
    a.asset_id,
    k.key_id,
    'CUSTOMER-BACKUP-001',
    'AES-256-GCM',
    TRUE
FROM protected_assets a
CROSS JOIN encryption_keys k
WHERE a.asset_name = 'CUSTOMER_DATABASE'
  AND k.key_name = 'CUSTOMER-DATA-KEY'
  AND k.key_status = 'ACTIVE';

INSERT INTO encrypted_backups (
    asset_id,
    key_id,
    backup_reference,
    algorithm,
    encrypted
)
SELECT
    asset_id,
    NULL,
    'INSECURE-BACKUP-001',
    'NONE',
    FALSE
FROM protected_assets
WHERE asset_name = 'SECURITY_AUDIT_BACKUP';

-- ------------------------------------------------------------
-- 21. FAILED ACCESS EXAMPLE
-- ------------------------------------------------------------

INSERT INTO security_audit (
    user_id,
    operation,
    outcome,
    details
)
SELECT
    user_id,
    'ACCESS',
    'DENIED',
    jsonb_build_object(
        'requested_operation', 'DECRYPT',
        'reason', 'Application role lacks decryption permission'
    )
FROM security_users
WHERE username = 'application_service';

-- ------------------------------------------------------------
-- 22. SECURITY QUERIES
-- ------------------------------------------------------------

-- Retrieve protected records without exposing plaintext.

SELECT
    record_id,
    record_reference,
    classification,
    algorithm,
    key_id,
    is_encrypted,
    created_at
FROM protected_records
ORDER BY record_id;

-- Retrieve encryption key lifecycle information.

SELECT
    key_name,
    key_version,
    algorithm,
    key_status,
    created_at,
    retired_at
FROM encryption_keys
ORDER BY key_name, key_version;

-- Evaluate encryption at rest.

SELECT *
FROM evaluate_storage_security();

-- Generate encryption compliance report.

SELECT *
FROM encryption_compliance_report
ORDER BY asset_id;

-- Evaluate all transport sessions.

SELECT
    t.session_id,
    t.application_name,
    evaluation.permitted,
    evaluation.violations
FROM transport_sessions t
CROSS JOIN LATERAL
    evaluate_transport_security(t.session_id) evaluation
ORDER BY t.session_id;

-- Evaluate backup compliance.

SELECT *
FROM backup_compliance_report;

-- Security event aggregation.

SELECT
    operation,
    outcome,
    COUNT(*) AS event_count
FROM security_audit
GROUP BY operation, outcome
ORDER BY operation, outcome;

-- Detect failed or denied operations.

SELECT
    audit_id,
    operation,
    outcome,
    details,
    event_time
FROM security_audit
WHERE outcome IN ('FAILURE', 'DENIED')
ORDER BY event_time DESC;

-- Identify records associated with retired or compromised keys.

SELECT
    r.record_reference,
    k.key_name,
    k.key_version,
    k.key_status
FROM protected_records r
JOIN encryption_keys k
    ON r.key_id = k.key_id
WHERE k.key_status IN ('RETIRED', 'COMPROMISED');

-- ------------------------------------------------------------
-- 23. KEY ROTATION EXAMPLE
-- ------------------------------------------------------------

CALL rotate_encryption_key(
    'CUSTOMER-DATA-KEY',
    (
        SELECT user_id
        FROM security_users
        WHERE username = 'security_admin'
    )
);

-- Verify key versions and lifecycle states.

SELECT
    key_name,
    key_version,
    key_status,
    activated_at,
    retired_at
FROM encryption_keys
WHERE key_name = 'CUSTOMER-DATA-KEY'
ORDER BY key_version;

-- ------------------------------------------------------------
-- 24. DECRYPTION EXAMPLE
--
-- Access to the function must be restricted in production.
-- ------------------------------------------------------------

SELECT decrypt_customer_record(
    r.record_id,
    r.key_id
) AS decrypted_customer_data
FROM protected_records r
WHERE r.record_reference = 'CUSTOMER-1001';

-- ------------------------------------------------------------
-- 25. DATABASE TLS CONFIGURATION INSPECTION
--
-- These settings report server configuration and session state.
-- Actual enforcement requires appropriate PostgreSQL server
-- configuration, certificate management, and role permissions.
-- ------------------------------------------------------------

SELECT
    name,
    setting,
    source
FROM pg_settings
WHERE name IN (
    'ssl',
    'ssl_min_protocol_version',
    'ssl_max_protocol_version'
)
ORDER BY name;

SELECT
    ssl,
    version,
    cipher,
    bits
FROM pg_stat_ssl
WHERE pid = pg_backend_pid();

-- ------------------------------------------------------------
-- 26. TRANSACTIONAL POLICY VALIDATION
-- ------------------------------------------------------------

DO $$
DECLARE
    v_noncompliant_records BIGINT;
    v_insecure_sessions BIGINT;
    v_unencrypted_backups BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO v_noncompliant_records
    FROM evaluate_storage_security()
    WHERE NOT permitted;

    SELECT COUNT(*)
    INTO v_insecure_sessions
    FROM transport_sessions t
    CROSS JOIN LATERAL
        evaluate_transport_security(t.session_id) e
    WHERE NOT e.permitted;

    SELECT COUNT(*)
    INTO v_unencrypted_backups
    FROM encrypted_backups
    WHERE NOT encrypted;

    RAISE NOTICE 'Noncompliant records: %',
        v_noncompliant_records;

    RAISE NOTICE 'Insecure transport sessions: %',
        v_insecure_sessions;

    RAISE NOTICE 'Unencrypted backups: %',
        v_unencrypted_backups;
END;
$$;

-- ------------------------------------------------------------
-- 27. PRIVILEGE MANAGEMENT
-- ------------------------------------------------------------

-- The following roles are created only if they do not exist.

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_roles
        WHERE rolname = 'data_security_reader'
    ) THEN
        CREATE ROLE data_security_reader NOLOGIN;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_roles
        WHERE rolname = 'data_security_auditor'
    ) THEN
        CREATE ROLE data_security_auditor NOLOGIN;
    END IF;
END;
$$;

REVOKE ALL ON SCHEMA data_security FROM PUBLIC;

GRANT USAGE ON SCHEMA data_security
TO data_security_reader, data_security_auditor;

GRANT SELECT ON
    protected_assets,
    protected_records,
    encryption_policies,
    encryption_compliance_report
TO data_security_reader;

GRANT SELECT ON
    security_audit,
    transport_sessions,
    backup_compliance_report
TO data_security_auditor;

REVOKE ALL ON encryption_keys FROM PUBLIC;

REVOKE ALL ON FUNCTION encrypt_customer_record(TEXT, TEXT, BIGINT)
FROM PUBLIC;

REVOKE ALL ON FUNCTION decrypt_customer_record(BIGINT, BIGINT)
FROM PUBLIC;

-- The reader can inspect encrypted metadata but cannot obtain key material.
REVOKE ALL ON encryption_keys
FROM data_security_reader, data_security_auditor;

COMMIT;

-- ============================================================
-- END OF DATA SECURITY SQL WORKFLOW
-- ============================================================
