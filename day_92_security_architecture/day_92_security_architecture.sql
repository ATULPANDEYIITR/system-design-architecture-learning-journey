/*
===============================================================================
SECURITY ARCHITECTURE
AUTHENTICATION, SESSIONS, TOKENS, OAUTH 2.0 AND JWT
PostgreSQL 15+

This script implements a relational authentication and authorization model.

Components:
1. Identity and account management
2. Password credential metadata
3. Server-side sessions
4. Opaque access and refresh tokens
5. JWT metadata and revocation
6. OAuth authorization transactions
7. OAuth authorization codes and PKCE
8. Roles and permissions
9. Authentication audit events
10. Security policies
11. Token rotation
12. Session and account revocation

Security boundary:
Password hashing, JWT signing, PKCE challenge calculation and TLS are
performed by trusted application services. PostgreSQL stores credential
metadata and enforces transactional state and relational integrity.

Execute using a database owner or an appropriately privileged deployment role.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS security;

SET search_path TO security, public;

-- ============================================================================
-- ENUMERATED DOMAIN STATES
-- ============================================================================

CREATE TYPE account_status AS ENUM (
    'active',
    'locked',
    'disabled'
);

CREATE TYPE session_status AS ENUM (
    'active',
    'expired',
    'revoked'
);

CREATE TYPE token_type AS ENUM (
    'access',
    'refresh'
);

CREATE TYPE oauth_transaction_status AS ENUM (
    'pending',
    'completed',
    'denied',
    'expired'
);

CREATE TYPE authentication_event_type AS ENUM (
    'registration',
    'login_success',
    'login_failure',
    'account_locked',
    'session_created',
    'session_revoked',
    'token_issued',
    'token_refreshed',
    'token_revoked',
    'token_replay_detected',
    'oauth_started',
    'oauth_completed',
    'oauth_failed',
    'authorization_denied'
);

-- ============================================================================
-- IDENTITIES
-- ============================================================================

CREATE TABLE users (
    user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    username VARCHAR(64) NOT NULL UNIQUE,

    email VARCHAR(254) NOT NULL UNIQUE,

    status account_status NOT NULL DEFAULT 'active',

    failed_login_attempts INTEGER NOT NULL DEFAULT 0,

    last_login_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT username_format CHECK (
        username ~ '^[A-Za-z0-9._-]{3,64}$'
    ),

    CONSTRAINT valid_email CHECK (
        email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    ),

    CONSTRAINT nonnegative_login_attempts CHECK (
        failed_login_attempts >= 0
    )
);

-- Password hashes are produced by the application using a modern
-- password hashing algorithm. Plaintext passwords are never stored.

CREATE TABLE password_credentials (
    credential_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL UNIQUE
        REFERENCES users(user_id) ON DELETE CASCADE,

    password_hash TEXT NOT NULL,

    password_algorithm VARCHAR(40) NOT NULL,

    password_parameters JSONB NOT NULL DEFAULT '{}'::jsonb,

    password_changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT nonempty_password_hash CHECK (
        length(password_hash) >= 32
    ),

    CONSTRAINT supported_password_algorithm CHECK (
        password_algorithm IN (
            'argon2id',
            'bcrypt',
            'pbkdf2-sha256'
        )
    ),

    CONSTRAINT valid_password_parameters CHECK (
        jsonb_typeof(password_parameters) = 'object'
    )
);

-- ============================================================================
-- ROLE-BASED ACCESS CONTROL
-- ============================================================================

CREATE TABLE roles (
    role_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    role_name VARCHAR(64) NOT NULL UNIQUE,

    description TEXT NOT NULL DEFAULT ''
);

CREATE TABLE permissions (
    permission_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    permission_name VARCHAR(100) NOT NULL UNIQUE,

    description TEXT NOT NULL DEFAULT ''
);

CREATE TABLE user_roles (
    user_id UUID NOT NULL
        REFERENCES users(user_id) ON DELETE CASCADE,

    role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,

    assigned_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    PRIMARY KEY (user_id, role_id)
);

CREATE TABLE role_permissions (
    role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,

    permission_id BIGINT NOT NULL
        REFERENCES permissions(permission_id) ON DELETE CASCADE,

    PRIMARY KEY (role_id, permission_id)
);

-- ============================================================================
-- SERVER-SIDE SESSIONS
-- ============================================================================

CREATE TABLE sessions (
    session_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    session_digest CHAR(64) NOT NULL UNIQUE,

    user_id UUID NOT NULL
        REFERENCES users(user_id) ON DELETE CASCADE,

    status session_status NOT NULL DEFAULT 'active',

    csrf_token_digest CHAR(64) NOT NULL,

    ip_address INET,

    user_agent TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    last_activity_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    revoked_at TIMESTAMPTZ,

    CONSTRAINT valid_session_expiration CHECK (
        expires_at > created_at
    ),

    CONSTRAINT valid_revocation_timestamp CHECK (
        (status = 'revoked' AND revoked_at IS NOT NULL)
        OR
        (status <> 'revoked' AND revoked_at IS NULL)
    )
);

CREATE INDEX idx_sessions_user_active
    ON sessions(user_id, expires_at)
    WHERE status = 'active';

CREATE INDEX idx_sessions_expiration
    ON sessions(expires_at);

-- ============================================================================
-- ACCESS AND REFRESH TOKENS
-- ============================================================================

CREATE TABLE token_families (
    family_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL
        REFERENCES users(user_id) ON DELETE CASCADE,

    compromised BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    compromised_at TIMESTAMPTZ
);

CREATE TABLE tokens (
    token_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    token_digest CHAR(64) NOT NULL UNIQUE,

    user_id UUID NOT NULL
        REFERENCES users(user_id) ON DELETE CASCADE,

    family_id UUID NOT NULL
        REFERENCES token_families(family_id) ON DELETE CASCADE,

    type token_type NOT NULL,

    issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    revoked_at TIMESTAMPTZ,

    replaced_by UUID REFERENCES tokens(token_id),

    CONSTRAINT valid_token_expiration CHECK (
        expires_at > issued_at
    ),

    CONSTRAINT valid_token_revocation CHECK (
        revoked_at IS NULL OR revoked_at >= issued_at
    )
);

CREATE INDEX idx_tokens_user_type
    ON tokens(user_id, type, expires_at);

CREATE INDEX idx_tokens_family
    ON tokens(family_id);

CREATE INDEX idx_tokens_expiration
    ON tokens(expires_at);

-- A refresh-token family contains the successive refresh credentials
-- issued during rotation. Reuse of a revoked credential compromises
-- the entire family.

-- ============================================================================
-- JWT REGISTRY AND REVOCATION
-- ============================================================================

CREATE TABLE jwt_registry (
    jwt_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    jti VARCHAR(128) NOT NULL UNIQUE,

    user_id UUID NOT NULL
        REFERENCES users(user_id) ON DELETE CASCADE,

    issuer VARCHAR(255) NOT NULL,

    audience VARCHAR(255) NOT NULL,

    algorithm VARCHAR(20) NOT NULL,

    issued_at TIMESTAMPTZ NOT NULL,

    expires_at TIMESTAMPTZ NOT NULL,

    revoked_at TIMESTAMPTZ,

    CONSTRAINT jwt_algorithm_allowed CHECK (
        algorithm IN ('HS256', 'RS256', 'ES256')
    ),

    CONSTRAINT valid_jwt_lifetime CHECK (
        expires_at > issued_at
    )
);

CREATE INDEX idx_jwt_active
    ON jwt_registry(user_id, expires_at)
    WHERE revoked_at IS NULL;

-- ============================================================================
-- OAUTH CLIENT REGISTRATION
-- ============================================================================

CREATE TABLE oauth_clients (
    client_id VARCHAR(128) PRIMARY KEY,

    client_name VARCHAR(150) NOT NULL,

    client_type VARCHAR(20) NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_client_type CHECK (
        client_type IN ('public', 'confidential')
    )
);

CREATE TABLE oauth_redirect_uris (
    redirect_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id VARCHAR(128) NOT NULL
        REFERENCES oauth_clients(client_id) ON DELETE CASCADE,

    redirect_uri TEXT NOT NULL,

    UNIQUE (client_id, redirect_uri)
);

-- ============================================================================
-- OAUTH AUTHORIZATION TRANSACTIONS
-- ============================================================================

CREATE TABLE oauth_transactions (
    transaction_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    client_id VARCHAR(128) NOT NULL
        REFERENCES oauth_clients(client_id),

    user_id UUID
        REFERENCES users(user_id),

    state_digest CHAR(64) NOT NULL UNIQUE,

    nonce_digest CHAR(64),

    code_challenge CHAR(43) NOT NULL,

    code_challenge_method VARCHAR(10) NOT NULL DEFAULT 'S256',

    redirect_uri TEXT NOT NULL,

    status oauth_transaction_status NOT NULL DEFAULT 'pending',

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_pkce_method CHECK (
        code_challenge_method = 'S256'
    ),

    CONSTRAINT valid_oauth_expiration CHECK (
        expires_at > created_at
    )
);

CREATE INDEX idx_oauth_pending
    ON oauth_transactions(expires_at)
    WHERE status = 'pending';

CREATE TABLE oauth_authorization_codes (
    authorization_code_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    code_digest CHAR(64) NOT NULL UNIQUE,

    transaction_id UUID NOT NULL UNIQUE
        REFERENCES oauth_transactions(transaction_id),

    user_id UUID NOT NULL
        REFERENCES users(user_id),

    client_id VARCHAR(128) NOT NULL
        REFERENCES oauth_clients(client_id),

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ============================================================================
-- SECURITY AUDIT
-- ============================================================================

CREATE TABLE authentication_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    user_id UUID REFERENCES users(user_id) ON DELETE SET NULL,

    event_type authentication_event_type NOT NULL,

    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    source_ip INET,

    correlation_id UUID,

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    CONSTRAINT valid_audit_details CHECK (
        jsonb_typeof(details) = 'object'
    )
);

CREATE INDEX idx_audit_user_time
    ON authentication_audit(user_id, event_time DESC);

CREATE INDEX idx_audit_event_time
    ON authentication_audit(event_type, event_time DESC);

-- ============================================================================
-- SECURITY POLICIES
-- ============================================================================

CREATE TABLE security_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(100) NOT NULL UNIQUE,

    required_reviews INTEGER NOT NULL DEFAULT 0,

    maximum_session_seconds INTEGER NOT NULL DEFAULT 1800,

    access_token_seconds INTEGER NOT NULL DEFAULT 900,

    refresh_token_seconds INTEGER NOT NULL DEFAULT 604800,

    maximum_failed_attempts INTEGER NOT NULL DEFAULT 5,

    require_mfa BOOLEAN NOT NULL DEFAULT FALSE,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT valid_policy_limits CHECK (
        required_reviews >= 0
        AND maximum_session_seconds BETWEEN 60 AND 86400
        AND access_token_seconds BETWEEN 60 AND 3600
        AND refresh_token_seconds BETWEEN 300 AND 2592000
        AND maximum_failed_attempts BETWEEN 1 AND 20
    )
);

-- ============================================================================
-- TIMESTAMP AND INTEGRITY TRIGGERS
-- ============================================================================

CREATE OR REPLACE FUNCTION update_modified_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_users_updated
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();

-- ============================================================================
-- AUDIT FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION record_authentication_event(
    p_user_id UUID,
    p_event authentication_event_type,
    p_ip INET DEFAULT NULL,
    p_details JSONB DEFAULT '{}'::jsonb
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    result_id BIGINT;
BEGIN
    IF jsonb_typeof(p_details) <> 'object' THEN
        RAISE EXCEPTION 'Audit details must be a JSON object';
    END IF;

    INSERT INTO authentication_audit (
        user_id,
        event_type,
        source_ip,
        details
    )
    VALUES (
        p_user_id,
        p_event,
        p_ip,
        p_details
    )
    RETURNING audit_id INTO result_id;

    RETURN result_id;
END;
$$;

-- ============================================================================
-- SESSION CREATION
-- ============================================================================

CREATE OR REPLACE FUNCTION create_session(
    p_user_id UUID,
    p_session_digest CHAR(64),
    p_csrf_digest CHAR(64),
    p_lifetime_seconds INTEGER,
    p_ip INET DEFAULT NULL,
    p_user_agent TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    result_id UUID;
    account account_status;
BEGIN
    IF p_lifetime_seconds NOT BETWEEN 60 AND 86400 THEN
        RAISE EXCEPTION 'Invalid session lifetime';
    END IF;

    SELECT status
    INTO account
    FROM users
    WHERE user_id = p_user_id
    FOR UPDATE;

    IF NOT FOUND OR account <> 'active' THEN
        RAISE EXCEPTION 'Account unavailable';
    END IF;

    INSERT INTO sessions (
        session_digest,
        user_id,
        csrf_token_digest,
        ip_address,
        user_agent,
        expires_at
    )
    VALUES (
        p_session_digest,
        p_user_id,
        p_csrf_digest,
        p_ip,
        p_user_agent,
        CURRENT_TIMESTAMP + make_interval(secs => p_lifetime_seconds)
    )
    RETURNING session_id INTO result_id;

    PERFORM record_authentication_event(
        p_user_id,
        'session_created',
        p_ip
    );

    RETURN result_id;
END;
$$;

-- ============================================================================
-- SESSION VALIDATION
-- ============================================================================

CREATE OR REPLACE FUNCTION validate_session(
    p_session_digest CHAR(64),
    p_csrf_digest CHAR(64) DEFAULT NULL,
    p_require_csrf BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    authenticated_user UUID,
    session_valid BOOLEAN,
    reason TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    s sessions%ROWTYPE;
    account account_status;
BEGIN
    SELECT *
    INTO s
    FROM sessions
    WHERE session_digest = p_session_digest
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT NULL::UUID, FALSE, 'session_not_found';
        RETURN;
    END IF;

    IF s.status <> 'active' THEN
        RETURN QUERY SELECT NULL::UUID, FALSE, 'session_not_active';
        RETURN;
    END IF;

    IF s.expires_at <= CURRENT_TIMESTAMP THEN
        UPDATE sessions
        SET status = 'expired'
        WHERE session_id = s.session_id;

        RETURN QUERY SELECT NULL::UUID, FALSE, 'session_expired';
        RETURN;
    END IF;

    IF p_require_csrf AND (
        p_csrf_digest IS NULL
        OR p_csrf_digest <> s.csrf_token_digest
    ) THEN
        RETURN QUERY SELECT NULL::UUID, FALSE, 'csrf_validation_failed';
        RETURN;
    END IF;

    SELECT status
    INTO account
    FROM users
    WHERE user_id = s.user_id;

    IF account <> 'active' THEN
        RETURN QUERY SELECT NULL::UUID, FALSE, 'account_unavailable';
        RETURN;
    END IF;

    UPDATE sessions
    SET last_activity_at = CURRENT_TIMESTAMP
    WHERE session_id = s.session_id;

    RETURN QUERY SELECT s.user_id, TRUE, 'authenticated';
END;
$$;

-- ============================================================================
-- LOGIN FAILURE AND ACCOUNT LOCKOUT
-- ============================================================================

CREATE OR REPLACE FUNCTION record_login_failure(
    p_user_id UUID,
    p_maximum_attempts INTEGER DEFAULT 5
)
RETURNS account_status
LANGUAGE plpgsql
AS $$
DECLARE
    failures INTEGER;
    new_status account_status;
BEGIN
    IF p_maximum_attempts NOT BETWEEN 1 AND 20 THEN
        RAISE EXCEPTION 'Invalid maximum attempt count';
    END IF;

    UPDATE users
    SET failed_login_attempts = failed_login_attempts + 1,
        status = CASE
            WHEN failed_login_attempts + 1 >= p_maximum_attempts
                THEN 'locked'::account_status
            ELSE status
        END
    WHERE user_id = p_user_id
    RETURNING failed_login_attempts, status
    INTO failures, new_status;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account not found';
    END IF;

    PERFORM record_authentication_event(
        p_user_id,
        CASE
            WHEN new_status = 'locked'
                THEN 'account_locked'::authentication_event_type
            ELSE 'login_failure'::authentication_event_type
        END,
        NULL,
        jsonb_build_object('failed_attempts', failures)
    );

    IF new_status = 'locked' THEN
        UPDATE sessions
        SET status = 'revoked',
            revoked_at = CURRENT_TIMESTAMP
        WHERE user_id = p_user_id
          AND status = 'active';
    END IF;

    RETURN new_status;
END;
$$;

-- ============================================================================
-- SUCCESSFUL LOGIN
-- ============================================================================

CREATE OR REPLACE FUNCTION record_login_success(
    p_user_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE users
    SET failed_login_attempts = 0,
        last_login_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id
      AND status = 'active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account unavailable';
    END IF;

    PERFORM record_authentication_event(
        p_user_id,
        'login_success'
    );
END;
$$;

-- ============================================================================
-- TOKEN ISSUANCE
-- ============================================================================

CREATE OR REPLACE FUNCTION issue_token(
    p_user_id UUID,
    p_family_id UUID,
    p_token_digest CHAR(64),
    p_type token_type,
    p_lifetime_seconds INTEGER
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    result_id UUID;
BEGIN
    IF p_lifetime_seconds <= 0 THEN
        RAISE EXCEPTION 'Invalid token lifetime';
    END IF;

    IF p_type = 'access' AND p_lifetime_seconds > 3600 THEN
        RAISE EXCEPTION 'Access token lifetime exceeds policy';
    END IF;

    IF p_type = 'refresh' AND p_lifetime_seconds > 2592000 THEN
        RAISE EXCEPTION 'Refresh token lifetime exceeds policy';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM users
        WHERE user_id = p_user_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Account unavailable';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM token_families
        WHERE family_id = p_family_id
          AND user_id = p_user_id
          AND compromised = FALSE
    ) THEN
        RAISE EXCEPTION 'Invalid token family';
    END IF;

    INSERT INTO tokens (
        token_digest,
        user_id,
        family_id,
        type,
        expires_at
    )
    VALUES (
        p_token_digest,
        p_user_id,
        p_family_id,
        p_type,
        CURRENT_TIMESTAMP + make_interval(secs => p_lifetime_seconds)
    )
    RETURNING token_id INTO result_id;

    PERFORM record_authentication_event(
        p_user_id,
        'token_issued',
        NULL,
        jsonb_build_object('type', p_type)
    );

    RETURN result_id;
END;
$$;

-- ============================================================================
-- REFRESH-TOKEN ROTATION
-- ============================================================================

CREATE OR REPLACE PROCEDURE rotate_refresh_token(
    p_old_digest CHAR(64),
    p_new_access_digest CHAR(64),
    p_new_refresh_digest CHAR(64)
)
LANGUAGE plpgsql
AS $$
DECLARE
    old_token tokens%ROWTYPE;
    new_access_id UUID;
    new_refresh_id UUID;
BEGIN
    SELECT *
    INTO old_token
    FROM tokens
    WHERE token_digest = p_old_digest
      AND type = 'refresh'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown refresh token';
    END IF;

    -- Reuse of a revoked refresh credential indicates possible theft.
    IF old_token.revoked_at IS NOT NULL THEN
        UPDATE token_families
        SET compromised = TRUE,
            compromised_at = CURRENT_TIMESTAMP
        WHERE family_id = old_token.family_id;

        UPDATE tokens
        SET revoked_at = COALESCE(
            revoked_at,
            CURRENT_TIMESTAMP
        )
        WHERE family_id = old_token.family_id;

        PERFORM record_authentication_event(
            old_token.user_id,
            'token_replay_detected',
            NULL,
            jsonb_build_object(
                'family_id', old_token.family_id
            )
        );

        RAISE EXCEPTION 'Refresh token replay detected';
    END IF;

    IF old_token.expires_at <= CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'Refresh token expired';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM token_families
        WHERE family_id = old_token.family_id
          AND compromised = FALSE
    ) THEN
        RAISE EXCEPTION 'Token family compromised';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM users
        WHERE user_id = old_token.user_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'Account unavailable';
    END IF;

    UPDATE tokens
    SET revoked_at = CURRENT_TIMESTAMP
    WHERE token_id = old_token.token_id;

    INSERT INTO tokens (
        token_digest,
        user_id,
        family_id,
        type,
        expires_at
    )
    VALUES (
        p_new_access_digest,
        old_token.user_id,
        old_token.family_id,
        'access',
        CURRENT_TIMESTAMP + INTERVAL '15 minutes'
    )
    RETURNING token_id INTO new_access_id;

    INSERT INTO tokens (
        token_digest,
        user_id,
        family_id,
        type,
        expires_at
    )
    VALUES (
        p_new_refresh_digest,
        old_token.user_id,
        old_token.family_id,
        'refresh',
        CURRENT_TIMESTAMP + INTERVAL '7 days'
    )
    RETURNING token_id INTO new_refresh_id;

    UPDATE tokens
    SET replaced_by = new_refresh_id
    WHERE token_id = old_token.token_id;

    PERFORM record_authentication_event(
        old_token.user_id,
        'token_refreshed'
    );
END;
$$;

-- ============================================================================
-- OAUTH TRANSACTION VALIDATION
-- ============================================================================

CREATE OR REPLACE FUNCTION complete_oauth_transaction(
    p_state_digest CHAR(64),
    p_client_id VARCHAR(128),
    p_code_challenge CHAR(43),
    p_user_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    transaction_record oauth_transactions%ROWTYPE;
BEGIN
    SELECT *
    INTO transaction_record
    FROM oauth_transactions
    WHERE state_digest = p_state_digest
      AND client_id = p_client_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'OAuth state not found';
    END IF;

    IF transaction_record.status <> 'pending' THEN
        RAISE EXCEPTION 'OAuth transaction already consumed';
    END IF;

    IF transaction_record.expires_at <= CURRENT_TIMESTAMP THEN
        UPDATE oauth_transactions
        SET status = 'expired'
        WHERE transaction_id = transaction_record.transaction_id;

        RAISE EXCEPTION 'OAuth transaction expired';
    END IF;

    IF transaction_record.code_challenge <> p_code_challenge THEN
        RAISE EXCEPTION 'PKCE challenge mismatch';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM oauth_clients
        WHERE client_id = p_client_id
          AND active = TRUE
    ) THEN
        RAISE EXCEPTION 'OAuth client unavailable';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM oauth_redirect_uris
        WHERE client_id = p_client_id
          AND redirect_uri = transaction_record.redirect_uri
    ) THEN
        RAISE EXCEPTION 'Unregistered redirect URI';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM users
        WHERE user_id = p_user_id
          AND status = 'active'
    ) THEN
        RAISE EXCEPTION 'User unavailable';
    END IF;

    UPDATE oauth_transactions
    SET status = 'completed',
        user_id = p_user_id,
        completed_at = CURRENT_TIMESTAMP
    WHERE transaction_id = transaction_record.transaction_id;

    RETURN transaction_record.transaction_id;
END;
$$;

-- ============================================================================
-- JWT REGISTRATION AND REVOCATION
-- ============================================================================

CREATE OR REPLACE FUNCTION register_jwt(
    p_jti VARCHAR(128),
    p_user_id UUID,
    p_issuer VARCHAR(255),
    p_audience VARCHAR(255),
    p_algorithm VARCHAR(20),
    p_issued_at TIMESTAMPTZ,
    p_expires_at TIMESTAMPTZ
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    result_id UUID;
BEGIN
    IF p_algorithm NOT IN ('HS256', 'RS256', 'ES256') THEN
        RAISE EXCEPTION 'Unsupported JWT algorithm';
    END IF;

    IF p_expires_at <= p_issued_at THEN
        RAISE EXCEPTION 'Invalid JWT lifetime';
    END IF;

    INSERT INTO jwt_registry (
        jti,
        user_id,
        issuer,
        audience,
        algorithm,
        issued_at,
        expires_at
    )
    VALUES (
        p_jti,
        p_user_id,
        p_issuer,
        p_audience,
        p_algorithm,
        p_issued_at,
        p_expires_at
    )
    RETURNING jwt_id INTO result_id;

    RETURN result_id;
END;
$$;

CREATE OR REPLACE FUNCTION revoke_jwt(p_jti VARCHAR(128))
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    affected INTEGER;
BEGIN
    UPDATE jwt_registry
    SET revoked_at = CURRENT_TIMESTAMP
    WHERE jti = p_jti
      AND revoked_at IS NULL;

    GET DIAGNOSTICS affected = ROW_COUNT;

    RETURN affected > 0;
END;
$$;

-- ============================================================================
-- ACCESS CONTROL VIEW
-- ============================================================================

CREATE OR REPLACE VIEW user_effective_permissions AS
SELECT
    u.user_id,
    u.username,
    r.role_name,
    p.permission_name
FROM users u
JOIN user_roles ur
    ON ur.user_id = u.user_id
JOIN roles r
    ON r.role_id = ur.role_id
JOIN role_permissions rp
    ON rp.role_id = r.role_id
JOIN permissions p
    ON p.permission_id = rp.permission_id
WHERE u.status = 'active';

-- ============================================================================
-- TOKEN VALIDATION VIEW
-- ============================================================================

CREATE OR REPLACE VIEW active_tokens AS
SELECT
    t.token_id,
    t.user_id,
    t.family_id,
    t.type,
    t.issued_at,
    t.expires_at
FROM tokens t
JOIN users u
    ON u.user_id = t.user_id
JOIN token_families f
    ON f.family_id = t.family_id
WHERE t.revoked_at IS NULL
  AND t.expires_at > CURRENT_TIMESTAMP
  AND f.compromised = FALSE
  AND u.status = 'active';

-- ============================================================================
-- SAMPLE ENTERPRISE IDENTITIES
-- ============================================================================

INSERT INTO users (
    user_id,
    username,
    email
)
VALUES
(
    '10000000-0000-0000-0000-000000000001',
    'security_admin',
    'security.admin@example.com'
),
(
    '10000000-0000-0000-0000-000000000002',
    'api_developer',
    'developer@example.com'
),
(
    '10000000-0000-0000-0000-000000000003',
    'finance_user',
    'finance@example.com'
),
(
    '10000000-0000-0000-0000-000000000004',
    'locked_user',
    'locked@example.com'
);

INSERT INTO password_credentials (
    user_id,
    password_hash,
    password_algorithm,
    password_parameters
)
SELECT
    user_id,
    '$argon2id$demo$application-generated-password-hash',
    'argon2id',
    '{"memory_cost":65536,"time_cost":3,"parallelism":4}'::jsonb
FROM users;

UPDATE users
SET status = 'locked',
    failed_login_attempts = 5
WHERE username = 'locked_user';

INSERT INTO roles (role_name, description)
VALUES
    ('admin', 'Enterprise security administrator'),
    ('developer', 'Application developer'),
    ('finance', 'Financial reporting user'),
    ('user', 'Standard authenticated user');

INSERT INTO permissions (permission_name, description)
VALUES
    ('security.manage', 'Manage security configuration'),
    ('api.read', 'Read application API data'),
    ('api.write', 'Modify application API data'),
    ('finance.read', 'Read financial reports');

INSERT INTO user_roles (user_id, role_id)
SELECT
    u.user_id,
    r.role_id
FROM users u
JOIN roles r ON
    (u.username = 'security_admin' AND r.role_name IN ('admin', 'user'))
    OR
    (u.username = 'api_developer' AND r.role_name IN ('developer', 'user'))
    OR
    (u.username = 'finance_user' AND r.role_name IN ('finance', 'user'))
    OR
    (u.username = 'locked_user' AND r.role_name = 'user');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.role_id, p.permission_id
FROM roles r
JOIN permissions p ON
    (r.role_name = 'admin')
    OR
    (r.role_name = 'developer' AND p.permission_name IN (
        'api.read', 'api.write'
    ))
    OR
    (r.role_name = 'finance' AND p.permission_name = 'finance.read')
    OR
    (r.role_name = 'user' AND p.permission_name = 'api.read');

INSERT INTO security_policies (
    policy_name,
    maximum_session_seconds,
    access_token_seconds,
    refresh_token_seconds,
    maximum_failed_attempts,
    require_mfa
)
VALUES (
    'enterprise_default',
    1800,
    900,
    604800,
    5,
    TRUE
);

INSERT INTO oauth_clients (
    client_id,
    client_name,
    client_type
)
VALUES (
    'enterprise-web-client',
    'Enterprise Web Application',
    'confidential'
);

INSERT INTO oauth_redirect_uris (
    client_id,
    redirect_uri
)
VALUES (
    'enterprise-web-client',
    'https://client.example/callback'
);

-- ============================================================================
-- SAMPLE SESSION
-- ============================================================================

INSERT INTO sessions (
    session_digest,
    user_id,
    csrf_token_digest,
    ip_address,
    user_agent,
    expires_at
)
VALUES (
    repeat('a', 64),
    '10000000-0000-0000-0000-000000000001',
    repeat('b', 64),
    '192.0.2.10',
    'Enterprise Browser',
    CURRENT_TIMESTAMP + INTERVAL '30 minutes'
);

-- ============================================================================
-- SAMPLE TOKEN FAMILY AND TOKENS
-- ============================================================================

INSERT INTO token_families (
    family_id,
    user_id
)
VALUES
(
    '20000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001'
),
(
    '20000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000002'
);

INSERT INTO tokens (
    token_digest,
    user_id,
    family_id,
    type,
    expires_at
)
VALUES
(
    repeat('c', 64),
    '10000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    'access',
    CURRENT_TIMESTAMP + INTERVAL '15 minutes'
),
(
    repeat('d', 64),
    '10000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    'refresh',
    CURRENT_TIMESTAMP + INTERVAL '7 days'
),
(
    repeat('e', 64),
    '10000000-0000-0000-0000-000000000002',
    '20000000-0000-0000-0000-000000000002',
    'refresh',
    CURRENT_TIMESTAMP + INTERVAL '7 days'
);

-- ============================================================================
-- SAMPLE JWT
-- ============================================================================

INSERT INTO jwt_registry (
    jti,
    user_id,
    issuer,
    audience,
    algorithm,
    issued_at,
    expires_at
)
VALUES (
    'enterprise-jwt-demo-001',
    '10000000-0000-0000-0000-000000000001',
    'enterprise-security',
    'enterprise-api',
    'HS256',
    CURRENT_TIMESTAMP,
    CURRENT_TIMESTAMP + INTERVAL '15 minutes'
);

-- ============================================================================
-- SAMPLE OAUTH TRANSACTION
-- ============================================================================

INSERT INTO oauth_transactions (
    client_id,
    user_id,
    state_digest,
    code_challenge,
    redirect_uri,
    expires_at
)
VALUES (
    'enterprise-web-client',
    '10000000-0000-0000-0000-000000000001',
    repeat('f', 64),
    repeat('g', 43),
    'https://client.example/callback',
    CURRENT_TIMESTAMP + INTERVAL '5 minutes'
);

-- ============================================================================
-- SAMPLE AUDIT EVENTS
-- ============================================================================

INSERT INTO authentication_audit (
    user_id,
    event_type,
    source_ip,
    details
)
VALUES
(
    '10000000-0000-0000-0000-000000000001',
    'login_success',
    '192.0.2.10',
    '{"method":"password","mfa":true}'
),
(
    '10000000-0000-0000-0000-000000000002',
    'token_issued',
    '192.0.2.20',
    '{"type":"refresh"}'
),
(
    '10000000-0000-0000-0000-000000000004',
    'account_locked',
    '192.0.2.30',
    '{"failed_attempts":5}'
);

COMMIT;

-- ============================================================================
-- QUERY 1: USER IDENTITY AND ROLE RETRIEVAL
-- ============================================================================

SELECT
    u.user_id,
    u.username,
    u.status,
    r.role_name
FROM users u
LEFT JOIN user_roles ur ON ur.user_id = u.user_id
LEFT JOIN roles r ON r.role_id = ur.role_id
ORDER BY u.username, r.role_name;

-- ============================================================================
-- QUERY 2: EFFECTIVE PERMISSION EVALUATION
-- ============================================================================

SELECT
    username,
    role_name,
    permission_name
FROM user_effective_permissions
ORDER BY username, permission_name;

-- ============================================================================
-- QUERY 3: ACTIVE SESSION RETRIEVAL
-- ============================================================================

SELECT
    s.session_id,
    u.username,
    s.created_at,
    s.last_activity_at,
    s.expires_at
FROM sessions s
JOIN users u ON u.user_id = s.user_id
WHERE s.status = 'active'
  AND s.expires_at > CURRENT_TIMESTAMP;

-- ============================================================================
-- QUERY 4: TOKEN LIFECYCLE REPORT
-- ============================================================================

SELECT
    u.username,
    t.type,
    COUNT(*) AS token_count,
    COUNT(*) FILTER (
        WHERE t.revoked_at IS NOT NULL
    ) AS revoked_count,
    COUNT(*) FILTER (
        WHERE t.expires_at <= CURRENT_TIMESTAMP
    ) AS expired_count
FROM tokens t
JOIN users u ON u.user_id = t.user_id
GROUP BY u.username, t.type
ORDER BY u.username, t.type;

-- ============================================================================
-- QUERY 5: ACCOUNT SECURITY EVALUATION
-- ============================================================================

SELECT
    username,
    status,
    failed_login_attempts,
    CASE
        WHEN status = 'locked' THEN 'MANUAL OR POLICY-BASED RECOVERY'
        WHEN failed_login_attempts >= 3 THEN 'ELEVATED LOGIN RISK'
        ELSE 'NORMAL'
    END AS security_assessment
FROM users
ORDER BY failed_login_attempts DESC;

-- ============================================================================
-- QUERY 6: OAUTH TRANSACTION VALIDATION
-- ============================================================================

SELECT
    ot.transaction_id,
    c.client_name,
    ot.status,
    ot.code_challenge_method,
    ot.expires_at,
    CASE
        WHEN ot.status <> 'pending' THEN 'NOT_PENDING'
        WHEN ot.expires_at <= CURRENT_TIMESTAMP THEN 'EXPIRED'
        WHEN c.active = FALSE THEN 'CLIENT_DISABLED'
        ELSE 'ELIGIBLE_FOR_APPLICATION_VALIDATION'
    END AS transaction_assessment
FROM oauth_transactions ot
JOIN oauth_clients c ON c.client_id = ot.client_id;

-- ============================================================================
-- QUERY 7: JWT REVOCATION REPORT
-- ============================================================================

SELECT
    jti,
    user_id,
    issuer,
    audience,
    issued_at,
    expires_at,
    CASE
        WHEN revoked_at IS NOT NULL THEN 'REVOKED'
        WHEN expires_at <= CURRENT_TIMESTAMP THEN 'EXPIRED'
        ELSE 'ACTIVE'
    END AS jwt_status
FROM jwt_registry;

-- ============================================================================
-- QUERY 8: SECURITY AUDIT AGGREGATION
-- ============================================================================

SELECT
    event_type,
    COUNT(*) AS total_events,
    COUNT(DISTINCT user_id) AS affected_accounts,
    MAX(event_time) AS latest_event
FROM authentication_audit
GROUP BY event_type
ORDER BY total_events DESC;

-- ============================================================================
-- QUERY 9: USERS WITH EXCESSIVE FAILED LOGIN ATTEMPTS
-- ============================================================================

SELECT
    username,
    failed_login_attempts,
    status
FROM users
WHERE failed_login_attempts >= 3
ORDER BY failed_login_attempts DESC;

-- ============================================================================
-- QUERY 10: ACCESS CONTROL DECISION
-- ============================================================================

SELECT
    u.username,
    p.permission_name,
    CASE
        WHEN u.status <> 'active' THEN 'DENY_ACCOUNT_UNAVAILABLE'
        WHEN p.permission_name IS NULL THEN 'DENY_PERMISSION_MISSING'
        ELSE 'ALLOW'
    END AS authorization_decision
FROM users u
LEFT JOIN user_effective_permissions p
    ON p.user_id = u.user_id
   AND p.permission_name = 'security.manage'
WHERE u.username = 'security_admin';

-- ============================================================================
-- QUERY 11: TOKEN FAMILIES REQUIRING INVESTIGATION
-- ============================================================================

SELECT
    f.family_id,
    u.username,
    f.compromised,
    f.compromised_at,
    COUNT(t.token_id) AS associated_tokens
FROM token_families f
JOIN users u ON u.user_id = f.user_id
LEFT JOIN tokens t ON t.family_id = f.family_id
GROUP BY
    f.family_id,
    u.username,
    f.compromised,
    f.compromised_at
HAVING f.compromised = TRUE
    OR COUNT(t.token_id) > 5;

-- ============================================================================
-- QUERY 12: SESSION CLEANUP CANDIDATES
-- ============================================================================

SELECT
    session_id,
    user_id,
    status,
    expires_at
FROM sessions
WHERE expires_at <= CURRENT_TIMESTAMP
   OR status IN ('expired', 'revoked');

-- ============================================================================
-- TRANSACTION: REVOKE ALL USER SESSIONS
-- ============================================================================

BEGIN;

UPDATE sessions
SET status = 'revoked',
    revoked_at = CURRENT_TIMESTAMP
WHERE user_id = '10000000-0000-0000-0000-000000000002'
  AND status = 'active';

SELECT record_authentication_event(
    '10000000-0000-0000-0000-000000000002',
    'session_revoked',
    NULL,
    '{"reason":"administrative_revocation"}'::jsonb
);

COMMIT;

-- ============================================================================
-- TRANSACTION: REVOKE A JWT
-- ============================================================================

BEGIN;

SELECT revoke_jwt('enterprise-jwt-demo-001');

COMMIT;

-- ============================================================================
-- TRANSACTION: DISABLE AN ACCOUNT AND REVOKE CREDENTIALS
-- ============================================================================

BEGIN;

UPDATE users
SET status = 'disabled'
WHERE username = 'api_developer';

UPDATE sessions
SET status = 'revoked',
    revoked_at = CURRENT_TIMESTAMP
WHERE user_id = '10000000-0000-0000-0000-000000000002'
  AND status = 'active';

UPDATE tokens
SET revoked_at = CURRENT_TIMESTAMP
WHERE user_id = '10000000-0000-0000-0000-000000000002'
  AND revoked_at IS NULL;

UPDATE jwt_registry
SET revoked_at = CURRENT_TIMESTAMP
WHERE user_id = '10000000-0000-0000-0000-000000000002'
  AND revoked_at IS NULL;

SELECT record_authentication_event(
    '10000000-0000-0000-0000-000000000002',
    'authorization_denied',
    NULL,
    '{"reason":"account_disabled"}'::jsonb
);

COMMIT;

-- ============================================================================
-- FINAL DATABASE INTEGRITY REPORT
-- ============================================================================

SELECT
    (SELECT COUNT(*) FROM users) AS total_users,
    (SELECT COUNT(*) FROM sessions) AS total_sessions,
    (SELECT COUNT(*) FROM tokens) AS total_tokens,
    (SELECT COUNT(*) FROM jwt_registry) AS registered_jwts,
    (SELECT COUNT(*) FROM oauth_transactions) AS oauth_transactions,
    (SELECT COUNT(*) FROM authentication_audit) AS audit_events;
