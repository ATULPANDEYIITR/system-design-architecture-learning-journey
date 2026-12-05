/*
 * ZERO TRUST ARCHITECTURE
 * Identity-Centric Security and Least Privilege
 *
 * PostgreSQL 15+
 *
 * Relational components:
 *   1. Organizations and identities
 *   2. Roles and permissions
 *   3. Managed devices and compliance
 *   4. Protected resources
 *   5. Authentication events
 *   6. Access policies
 *   7. Policy role and permission mappings
 *   8. Access requests
 *   9. Policy evaluation
 *  10. Access grants and revocation
 *  11. Immutable-style audit events
 *  12. Reporting and monitoring
 *
 * The schema uses explicit deny-by-default authorization.
 * Database ownership and application permissions should be
 * configured separately for production deployments.
 */

BEGIN;

DROP SCHEMA IF EXISTS zero_trust CASCADE;

CREATE SCHEMA zero_trust;

SET search_path TO zero_trust, public;

-- ==========================================================
-- 1. ENUMERATED DOMAIN TYPES
-- ==========================================================

CREATE TYPE identity_status AS ENUM (
    'ACTIVE',
    'SUSPENDED',
    'DISABLED'
);

CREATE TYPE authentication_level AS ENUM (
    'PASSWORD',
    'MFA',
    'PHISHING_RESISTANT'
);

CREATE TYPE device_status AS ENUM (
    'COMPLIANT',
    'NON_COMPLIANT',
    'UNKNOWN',
    'REVOKED'
);

CREATE TYPE resource_sensitivity AS ENUM (
    'PUBLIC',
    'INTERNAL',
    'CONFIDENTIAL',
    'RESTRICTED'
);

CREATE TYPE access_action AS ENUM (
    'READ',
    'WRITE',
    'DELETE',
    'EXECUTE'
);

CREATE TYPE decision_status AS ENUM (
    'ALLOW',
    'DENY',
    'STEP_UP'
);

CREATE TYPE grant_status AS ENUM (
    'ACTIVE',
    'REVOKED',
    'EXPIRED'
);

CREATE TYPE review_event_type AS ENUM (
    'AUTHENTICATION',
    'DEVICE_VERIFICATION',
    'POLICY_EVALUATION',
    'ACCESS_GRANTED',
    'ACCESS_DENIED',
    'GRANT_REVOKED'
);

-- ==========================================================
-- 2. ORGANIZATIONAL STRUCTURE
-- ==========================================================

CREATE TABLE departments (
    department_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    department_name VARCHAR(100) NOT NULL UNIQUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ==========================================================
-- 3. IDENTITY MANAGEMENT
-- ==========================================================

CREATE TABLE identities (
    identity_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    external_subject_id VARCHAR(128) NOT NULL UNIQUE,

    username VARCHAR(150) NOT NULL UNIQUE,

    department_id BIGINT NOT NULL
        REFERENCES departments(department_id),

    status identity_status NOT NULL DEFAULT 'ACTIVE',

    authentication_method authentication_level NOT NULL
        DEFAULT 'PASSWORD',

    mfa_verified BOOLEAN NOT NULL DEFAULT FALSE,

    last_authenticated_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT identity_external_subject_valid
        CHECK (LENGTH(TRIM(external_subject_id)) > 0)
);

CREATE INDEX idx_identities_department
    ON identities(department_id);

CREATE INDEX idx_identities_active
    ON identities(identity_id)
    WHERE status = 'ACTIVE';

-- ==========================================================
-- 4. ROLE-BASED IDENTITY ASSIGNMENTS
-- ==========================================================

CREATE TABLE roles (
    role_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    role_name VARCHAR(80) NOT NULL UNIQUE,

    description TEXT NOT NULL
);

CREATE TABLE identity_roles (
    identity_id BIGINT NOT NULL
        REFERENCES identities(identity_id) ON DELETE CASCADE,

    role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,

    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    assigned_by BIGINT
        REFERENCES identities(identity_id),

    PRIMARY KEY (identity_id, role_id)
);

CREATE INDEX idx_identity_roles_role
    ON identity_roles(role_id);

-- ==========================================================
-- 5. DEVICE MANAGEMENT
-- ==========================================================

CREATE TABLE devices (
    device_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    device_fingerprint_hash CHAR(64) NOT NULL UNIQUE,

    owner_identity_id BIGINT NOT NULL
        REFERENCES identities(identity_id),

    device_name VARCHAR(150) NOT NULL,

    operating_system VARCHAR(100) NOT NULL,

    managed BOOLEAN NOT NULL DEFAULT FALSE,

    status device_status NOT NULL DEFAULT 'UNKNOWN',

    last_verified_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT revoked_device_timestamp
        CHECK (
            (status = 'REVOKED' AND revoked_at IS NOT NULL)
            OR
            (status <> 'REVOKED' AND revoked_at IS NULL)
        )
);

CREATE INDEX idx_devices_owner
    ON devices(owner_identity_id);

CREATE INDEX idx_devices_compliance
    ON devices(status, last_verified_at);

-- ==========================================================
-- 6. PROTECTED RESOURCES
-- ==========================================================

CREATE TABLE resources (
    resource_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    resource_code VARCHAR(100) NOT NULL UNIQUE,

    resource_name VARCHAR(200) NOT NULL,

    department_id BIGINT NOT NULL
        REFERENCES departments(department_id),

    sensitivity resource_sensitivity NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_resources_department
    ON resources(department_id);

CREATE INDEX idx_resources_sensitivity
    ON resources(sensitivity);

-- ==========================================================
-- 7. ACCESS POLICIES
-- ==========================================================

CREATE TABLE access_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    policy_code VARCHAR(100) NOT NULL UNIQUE,

    resource_id BIGINT NOT NULL UNIQUE
        REFERENCES resources(resource_id),

    minimum_authentication authentication_level NOT NULL,

    require_mfa BOOLEAN NOT NULL DEFAULT TRUE,

    require_compliant_device BOOLEAN NOT NULL DEFAULT TRUE,

    require_managed_device BOOLEAN NOT NULL DEFAULT TRUE,

    require_same_department BOOLEAN NOT NULL DEFAULT FALSE,

    maximum_risk INTEGER NOT NULL DEFAULT 40,

    maximum_session_minutes INTEGER NOT NULL DEFAULT 15,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT policy_risk_valid
        CHECK (maximum_risk BETWEEN 0 AND 100),

    CONSTRAINT policy_session_valid
        CHECK (maximum_session_minutes BETWEEN 1 AND 60)
);

-- Role assignments are separate from the policy definition.

CREATE TABLE policy_allowed_roles (
    policy_id BIGINT NOT NULL
        REFERENCES access_policies(policy_id) ON DELETE CASCADE,

    role_id BIGINT NOT NULL
        REFERENCES roles(role_id),

    PRIMARY KEY (policy_id, role_id)
);

-- Permissions are explicit. An absent permission means denial.

CREATE TABLE policy_allowed_actions (
    policy_id BIGINT NOT NULL
        REFERENCES access_policies(policy_id) ON DELETE CASCADE,

    action access_action NOT NULL,

    PRIMARY KEY (policy_id, action)
);

CREATE INDEX idx_policy_enabled
    ON access_policies(resource_id)
    WHERE enabled = TRUE;

-- ==========================================================
-- 8. AUTHENTICATION EVENTS
-- ==========================================================

CREATE TABLE authentication_events (
    authentication_event_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    identity_id BIGINT NOT NULL
        REFERENCES identities(identity_id),

    authentication_level authentication_level NOT NULL,

    success BOOLEAN NOT NULL,

    mfa_completed BOOLEAN NOT NULL DEFAULT FALSE,

    source_ip INET NOT NULL,

    authenticated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_authentication_identity_time
    ON authentication_events(identity_id, authenticated_at DESC);

CREATE INDEX idx_authentication_failures
    ON authentication_events(authenticated_at DESC)
    WHERE success = FALSE;

-- ==========================================================
-- 9. ACCESS REQUESTS
-- ==========================================================

CREATE TABLE access_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    identity_id BIGINT NOT NULL
        REFERENCES identities(identity_id),

    device_id BIGINT NOT NULL
        REFERENCES devices(device_id),

    resource_id BIGINT NOT NULL
        REFERENCES resources(resource_id),

    requested_action access_action NOT NULL,

    source_ip INET NOT NULL,

    location_code VARCHAR(100) NOT NULL,

    base_risk INTEGER NOT NULL DEFAULT 0,

    known_network BOOLEAN NOT NULL DEFAULT FALSE,

    impossible_travel BOOLEAN NOT NULL DEFAULT FALSE,

    suspicious_behavior BOOLEAN NOT NULL DEFAULT FALSE,

    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT request_risk_valid
        CHECK (base_risk BETWEEN 0 AND 100)
);

CREATE INDEX idx_access_requests_identity_time
    ON access_requests(identity_id, requested_at DESC);

CREATE INDEX idx_access_requests_resource_time
    ON access_requests(resource_id, requested_at DESC);

-- ==========================================================
-- 10. ACCESS EVALUATIONS
-- ==========================================================

CREATE TABLE access_evaluations (
    evaluation_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    request_id BIGINT NOT NULL UNIQUE
        REFERENCES access_requests(request_id),

    policy_id BIGINT
        REFERENCES access_policies(policy_id),

    decision decision_status NOT NULL,

    calculated_risk INTEGER NOT NULL,

    decision_reason TEXT NOT NULL,

    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT calculated_risk_valid
        CHECK (calculated_risk BETWEEN 0 AND 100)
);

CREATE INDEX idx_evaluations_decision_time
    ON access_evaluations(decision, evaluated_at DESC);

-- ==========================================================
-- 11. SHORT-LIVED ACCESS GRANTS
-- ==========================================================

CREATE TABLE access_grants (
    grant_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    evaluation_id BIGINT NOT NULL UNIQUE
        REFERENCES access_evaluations(evaluation_id),

    identity_id BIGINT NOT NULL
        REFERENCES identities(identity_id),

    device_id BIGINT NOT NULL
        REFERENCES devices(device_id),

    resource_id BIGINT NOT NULL
        REFERENCES resources(resource_id),

    permitted_action access_action NOT NULL,

    status grant_status NOT NULL DEFAULT 'ACTIVE',

    issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL,

    revoked_at TIMESTAMPTZ,

    CONSTRAINT grant_expiration_valid
        CHECK (expires_at > issued_at),

    CONSTRAINT grant_revocation_valid
        CHECK (
            (status = 'REVOKED' AND revoked_at IS NOT NULL)
            OR
            (status <> 'REVOKED' AND revoked_at IS NULL)
        )
);

CREATE INDEX idx_grants_identity
    ON access_grants(identity_id, status);

CREATE INDEX idx_grants_expiration
    ON access_grants(expires_at)
    WHERE status = 'ACTIVE';

-- ==========================================================
-- 12. AUDIT EVENTS
-- ==========================================================

CREATE TABLE audit_events (
    audit_event_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    event_type review_event_type NOT NULL,

    identity_id BIGINT
        REFERENCES identities(identity_id),

    device_id BIGINT
        REFERENCES devices(device_id),

    resource_id BIGINT
        REFERENCES resources(resource_id),

    request_id BIGINT
        REFERENCES access_requests(request_id),

    evaluation_id BIGINT
        REFERENCES access_evaluations(evaluation_id),

    grant_id UUID
        REFERENCES access_grants(grant_id),

    event_description TEXT NOT NULL,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_identity_time
    ON audit_events(identity_id, occurred_at DESC);

CREATE INDEX idx_audit_event_type_time
    ON audit_events(event_type, occurred_at DESC);

-- ==========================================================
-- 13. DATABASE INTEGRITY TRIGGERS
-- ==========================================================

-- A revoked device cannot be silently reactivated.

CREATE OR REPLACE FUNCTION enforce_device_revocation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.status = 'REVOKED'
       AND NEW.status <> 'REVOKED' THEN
        RAISE EXCEPTION
            'Revoked devices cannot be reactivated';
    END IF;

    IF NEW.status = 'REVOKED'
       AND NEW.revoked_at IS NULL THEN
        NEW.revoked_at := NOW();
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_device_revocation
BEFORE UPDATE ON devices
FOR EACH ROW
EXECUTE FUNCTION enforce_device_revocation();


-- Grant issuance requires an ALLOW evaluation.

CREATE OR REPLACE FUNCTION enforce_grant_issuance()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    evaluation_decision decision_status;
    request_identity BIGINT;
    request_device BIGINT;
    request_resource BIGINT;
    request_action access_action;
    maximum_minutes INTEGER;
BEGIN
    SELECT
        ae.decision,
        ar.identity_id,
        ar.device_id,
        ar.resource_id,
        ar.requested_action,
        ap.maximum_session_minutes
    INTO
        evaluation_decision,
        request_identity,
        request_device,
        request_resource,
        request_action,
        maximum_minutes
    FROM access_evaluations ae
    JOIN access_requests ar
        ON ar.request_id = ae.request_id
    JOIN access_policies ap
        ON ap.policy_id = ae.policy_id
    WHERE ae.evaluation_id = NEW.evaluation_id
    FOR UPDATE OF ae;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Evaluation or applicable policy not found';
    END IF;

    IF evaluation_decision <> 'ALLOW' THEN
        RAISE EXCEPTION
            'Grant issuance requires ALLOW decision';
    END IF;

    IF NEW.identity_id <> request_identity
       OR NEW.device_id <> request_device
       OR NEW.resource_id <> request_resource
       OR NEW.permitted_action <> request_action THEN
        RAISE EXCEPTION
            'Grant scope does not match evaluated request';
    END IF;

    IF NEW.issued_at < NOW() - INTERVAL '1 minute'
       OR NEW.issued_at > NOW() + INTERVAL '1 minute' THEN
        RAISE EXCEPTION
            'Invalid grant issuance timestamp';
    END IF;

    IF NEW.expires_at >
       NEW.issued_at + maximum_minutes * INTERVAL '1 minute' THEN
        RAISE EXCEPTION
            'Grant exceeds maximum policy duration';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_grant_issuance
BEFORE INSERT ON access_grants
FOR EACH ROW
EXECUTE FUNCTION enforce_grant_issuance();


-- ==========================================================
-- 14. RISK CALCULATION FUNCTION
-- ==========================================================

CREATE OR REPLACE FUNCTION calculate_risk(
    p_base_risk INTEGER,
    p_known_network BOOLEAN,
    p_location VARCHAR,
    p_impossible_travel BOOLEAN,
    p_suspicious_behavior BOOLEAN
)
RETURNS INTEGER
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    calculated INTEGER;
BEGIN
    IF p_base_risk NOT BETWEEN 0 AND 100 THEN
        RAISE EXCEPTION 'Invalid base risk';
    END IF;

    calculated := p_base_risk;

    IF NOT p_known_network THEN
        calculated := calculated + 10;
    END IF;

    IF p_location = 'UNKNOWN' THEN
        calculated := calculated + 15;
    END IF;

    IF p_impossible_travel THEN
        calculated := calculated + 30;
    END IF;

    IF p_suspicious_behavior THEN
        calculated := calculated + 25;
    END IF;

    RETURN LEAST(calculated, 100);
END;
$$;

-- ==========================================================
-- 15. POLICY DECISION FUNCTION
-- ==========================================================

CREATE OR REPLACE FUNCTION evaluate_access(
    p_request_id BIGINT
)
RETURNS TABLE (
    result_evaluation_id BIGINT,
    result_decision decision_status,
    result_reason TEXT,
    result_risk INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    req RECORD;
    selected_policy RECORD;

    identity_active BOOLEAN;
    identity_auth authentication_level;
    identity_mfa BOOLEAN;
    identity_department BIGINT;

    device_owner BIGINT;
    device_compliance device_status;
    device_managed BOOLEAN;
    device_verified TIMESTAMPTZ;

    resource_department BIGINT;
    resource_active BOOLEAN;

    calculated_risk INTEGER;

    selected_decision decision_status;
    reason TEXT;

    evaluation_id BIGINT;
BEGIN
    SELECT *
    INTO req
    FROM access_requests
    WHERE request_id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Access request not found';
    END IF;

    IF req.requested_at > NOW() + INTERVAL '1 minute'
       OR req.requested_at < NOW() - INTERVAL '5 minutes' THEN
        RAISE EXCEPTION 'Access request context is stale';
    END IF;

    SELECT
        status = 'ACTIVE',
        authentication_method,
        mfa_verified,
        department_id
    INTO
        identity_active,
        identity_auth,
        identity_mfa,
        identity_department
    FROM identities
    WHERE identity_id = req.identity_id
    FOR SHARE;

    SELECT
        owner_identity_id,
        status,
        managed,
        last_verified_at
    INTO
        device_owner,
        device_compliance,
        device_managed,
        device_verified
    FROM devices
    WHERE device_id = req.device_id
    FOR SHARE;

    SELECT
        department_id,
        active
    INTO
        resource_department,
        resource_active
    FROM resources
    WHERE resource_id = req.resource_id
    FOR SHARE;

    SELECT
        ap.policy_id,
        ap.minimum_authentication,
        ap.require_mfa,
        ap.require_compliant_device,
        ap.require_managed_device,
        ap.require_same_department,
        ap.maximum_risk,
        ap.maximum_session_minutes,
        ap.enabled
    INTO selected_policy
    FROM access_policies ap
    WHERE ap.resource_id = req.resource_id
    FOR SHARE;

    calculated_risk := calculate_risk(
        req.base_risk,
        req.known_network,
        req.location_code,
        req.impossible_travel,
        req.suspicious_behavior
    );

    selected_decision := 'DENY';
    reason := 'Default deny';

    IF identity_active IS DISTINCT FROM TRUE THEN
        reason := 'Identity inactive or missing';

    ELSIF device_owner IS NULL THEN
        reason := 'Device missing';

    ELSIF device_owner <> req.identity_id THEN
        reason := 'Device ownership mismatch';

    ELSIF device_compliance IS DISTINCT FROM 'COMPLIANT' THEN
        reason := 'Device not compliant';

    ELSIF device_verified IS NULL
       OR device_verified > NOW() + INTERVAL '1 minute'
       OR device_verified < NOW() - INTERVAL '15 minutes' THEN
        reason := 'Device verification expired';

    ELSIF resource_active IS DISTINCT FROM TRUE THEN
        reason := 'Resource inactive or missing';

    ELSIF selected_policy.policy_id IS NULL THEN
        reason := 'No applicable policy';

    ELSIF selected_policy.enabled IS DISTINCT FROM TRUE THEN
        reason := 'Policy disabled';

    ELSIF selected_policy.require_compliant_device
       AND device_compliance <> 'COMPLIANT' THEN
        reason := 'Compliant device required';

    ELSIF selected_policy.require_managed_device
       AND device_managed IS NOT TRUE THEN
        reason := 'Managed device required';

    ELSIF selected_policy.require_same_department
       AND identity_department <> resource_department THEN
        reason := 'Department boundary violation';

    ELSIF calculated_risk > selected_policy.maximum_risk THEN
        reason := 'Risk threshold exceeded';

    ELSIF NOT EXISTS (
        SELECT 1
        FROM identity_roles ir
        JOIN policy_allowed_roles par
            ON par.role_id = ir.role_id
        WHERE ir.identity_id = req.identity_id
          AND par.policy_id = selected_policy.policy_id
    ) THEN
        reason := 'No authorized role';

    ELSIF NOT EXISTS (
        SELECT 1
        FROM policy_allowed_actions paa
        WHERE paa.policy_id = selected_policy.policy_id
          AND paa.action = req.requested_action
    ) THEN
        reason := 'Action not permitted';

    ELSIF
        CASE identity_auth
            WHEN 'PASSWORD' THEN 1
            WHEN 'MFA' THEN 2
            WHEN 'PHISHING_RESISTANT' THEN 3
        END
        <
        CASE selected_policy.minimum_authentication
            WHEN 'PASSWORD' THEN 1
            WHEN 'MFA' THEN 2
            WHEN 'PHISHING_RESISTANT' THEN 3
        END
        THEN
            selected_decision := 'STEP_UP';
            reason := 'Stronger authentication required';

    ELSIF selected_policy.require_mfa
       AND identity_mfa IS NOT TRUE THEN
        selected_decision := 'STEP_UP';
        reason := 'MFA verification required';

    ELSE
        selected_decision := 'ALLOW';
        reason := 'All policy conditions satisfied';
    END IF;

    INSERT INTO access_evaluations (
        request_id,
        policy_id,
        decision,
        calculated_risk,
        decision_reason
    )
    VALUES (
        p_request_id,
        selected_policy.policy_id,
        selected_decision,
        calculated_risk,
        reason
    )
    RETURNING evaluation_id INTO evaluation_id;

    INSERT INTO audit_events (
        event_type,
        identity_id,
        device_id,
        resource_id,
        request_id,
        evaluation_id,
        event_description
    )
    VALUES (
        'POLICY_EVALUATION',
        req.identity_id,
        req.device_id,
        req.resource_id,
        req.request_id,
        evaluation_id,
        reason
    );

    RETURN QUERY
    SELECT
        evaluation_id,
        selected_decision,
        reason,
        calculated_risk;
END;
$$;

-- ==========================================================
-- 16. ACCESS GRANT ISSUANCE PROCEDURE
-- ==========================================================

CREATE OR REPLACE PROCEDURE issue_access_grant(
    p_evaluation_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    evaluation RECORD;
    request RECORD;
    policy_duration INTEGER;
    generated_grant UUID;
BEGIN
    SELECT *
    INTO evaluation
    FROM access_evaluations
    WHERE evaluation_id = p_evaluation_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Evaluation not found';
    END IF;

    IF evaluation.decision <> 'ALLOW' THEN
        RAISE EXCEPTION
            'Cannot issue grant for non-ALLOW decision';
    END IF;

    SELECT *
    INTO request
    FROM access_requests
    WHERE request_id = evaluation.request_id
    FOR UPDATE;

    SELECT maximum_session_minutes
    INTO policy_duration
    FROM access_policies
    WHERE policy_id = evaluation.policy_id
      AND enabled = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active policy not found';
    END IF;

    INSERT INTO access_grants (
        evaluation_id,
        identity_id,
        device_id,
        resource_id,
        permitted_action,
        issued_at,
        expires_at
    )
    VALUES (
        p_evaluation_id,
        request.identity_id,
        request.device_id,
        request.resource_id,
        request.requested_action,
        NOW(),
        NOW() + policy_duration * INTERVAL '1 minute'
    )
    RETURNING grant_id INTO generated_grant;

    INSERT INTO audit_events (
        event_type,
        identity_id,
        device_id,
        resource_id,
        request_id,
        evaluation_id,
        grant_id,
        event_description
    )
    VALUES (
        'ACCESS_GRANTED',
        request.identity_id,
        request.device_id,
        request.resource_id,
        request.request_id,
        p_evaluation_id,
        generated_grant,
        'Short-lived scoped access grant issued'
    );
END;
$$;

-- ==========================================================
-- 17. GRANT VALIDATION FUNCTION
-- ==========================================================

CREATE OR REPLACE FUNCTION validate_access_grant(
    p_grant_id UUID,
    p_identity_id BIGINT,
    p_device_id BIGINT,
    p_resource_id BIGINT,
    p_action access_action
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    grant_record RECORD;
BEGIN
    SELECT *
    INTO grant_record
    FROM access_grants
    WHERE grant_id = p_grant_id;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF grant_record.status <> 'ACTIVE' THEN
        RETURN FALSE;
    END IF;

    IF grant_record.expires_at <= NOW() THEN
        RETURN FALSE;
    END IF;

    IF grant_record.identity_id <> p_identity_id
       OR grant_record.device_id <> p_device_id
       OR grant_record.resource_id <> p_resource_id
       OR grant_record.permitted_action <> p_action THEN
        RETURN FALSE;
    END IF;

    RETURN TRUE;
END;
$$;

-- ==========================================================
-- 18. GRANT REVOCATION PROCEDURE
-- ==========================================================

CREATE OR REPLACE PROCEDURE revoke_access_grant(
    p_grant_id UUID
)
LANGUAGE plpgsql
AS $$
DECLARE
    grant_record RECORD;
BEGIN
    UPDATE access_grants
    SET
        status = 'REVOKED',
        revoked_at = NOW()
    WHERE grant_id = p_grant_id
      AND status = 'ACTIVE'
    RETURNING * INTO grant_record;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Active grant not found';
    END IF;

    INSERT INTO audit_events (
        event_type,
        identity_id,
        device_id,
        resource_id,
        grant_id,
        event_description
    )
    VALUES (
        'GRANT_REVOKED',
        grant_record.identity_id,
        grant_record.device_id,
        grant_record.resource_id,
        grant_record.grant_id,
        'Access grant explicitly revoked'
    );
END;
$$;

-- ==========================================================
-- 19. REPORTING VIEWS
-- ==========================================================

CREATE VIEW access_decision_report AS
SELECT
    ae.evaluation_id,
    ar.request_id,
    i.username,
    d.device_name,
    r.resource_name,
    ar.requested_action,
    ae.decision,
    ae.calculated_risk,
    ae.decision_reason,
    ae.evaluated_at
FROM access_evaluations ae
JOIN access_requests ar
    ON ar.request_id = ae.request_id
JOIN identities i
    ON i.identity_id = ar.identity_id
JOIN devices d
    ON d.device_id = ar.device_id
JOIN resources r
    ON r.resource_id = ar.resource_id;

CREATE VIEW active_grant_report AS
SELECT
    g.grant_id,
    i.username,
    d.device_name,
    r.resource_name,
    g.permitted_action,
    g.issued_at,
    g.expires_at,
    g.status
FROM access_grants g
JOIN identities i
    ON i.identity_id = g.identity_id
JOIN devices d
    ON d.device_id = g.device_id
JOIN resources r
    ON r.resource_id = g.resource_id
WHERE g.status = 'ACTIVE'
  AND g.expires_at > NOW();

-- ==========================================================
-- 20. SAMPLE ORGANIZATIONAL DATA
-- ==========================================================

INSERT INTO departments (department_name)
VALUES
    ('security'),
    ('operations'),
    ('finance'),
    ('technology');

INSERT INTO roles (role_name, description)
VALUES
    ('EMPLOYEE', 'Standard organizational employee'),
    ('SECURITY_ANALYST', 'Authorized security operations analyst'),
    ('ADMINISTRATOR', 'Privileged infrastructure administrator'),
    ('SERVICE_ACCOUNT', 'Non-human application identity');

INSERT INTO identities (
    external_subject_id,
    username,
    department_id,
    status,
    authentication_method,
    mfa_verified
)
VALUES
(
    'SUB-001',
    'security.analyst',
    (SELECT department_id FROM departments
     WHERE department_name = 'security'),
    'ACTIVE',
    'PHISHING_RESISTANT',
    TRUE
),
(
    'SUB-002',
    'operations.employee',
    (SELECT department_id FROM departments
     WHERE department_name = 'operations'),
    'ACTIVE',
    'MFA',
    TRUE
),
(
    'SUB-003',
    'security.admin',
    (SELECT department_id FROM departments
     WHERE department_name = 'security'),
    'ACTIVE',
    'PHISHING_RESISTANT',
    TRUE
),
(
    'SUB-004',
    'inactive.employee',
    (SELECT department_id FROM departments
     WHERE department_name = 'operations'),
    'DISABLED',
    'PASSWORD',
    FALSE
);

INSERT INTO identity_roles (identity_id, role_id)
SELECT
    i.identity_id,
    r.role_id
FROM (
    VALUES
        ('security.analyst', 'SECURITY_ANALYST'),
        ('operations.employee', 'EMPLOYEE'),
        ('security.admin', 'ADMINISTRATOR')
) AS assignments(username, role_name)
JOIN identities i ON i.username = assignments.username
JOIN roles r ON r.role_name = assignments.role_name;

-- ==========================================================
-- 21. SAMPLE DEVICES
-- ==========================================================

INSERT INTO devices (
    device_fingerprint_hash,
    owner_identity_id,
    device_name,
    operating_system,
    managed,
    status,
    last_verified_at
)
VALUES
(
    REPEAT('a', 64),
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    'Security Workstation',
    'Windows 11',
    TRUE,
    'COMPLIANT',
    NOW()
),
(
    REPEAT('b', 64),
    (SELECT identity_id FROM identities
     WHERE username = 'operations.employee'),
    'Operations Laptop',
    'Windows 11',
    TRUE,
    'COMPLIANT',
    NOW()
),
(
    REPEAT('c', 64),
    (SELECT identity_id FROM identities
     WHERE username = 'security.admin'),
    'Administrator Workstation',
    'Linux',
    TRUE,
    'COMPLIANT',
    NOW()
),
(
    REPEAT('d', 64),
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    'Unmanaged Test Device',
    'Unknown',
    FALSE,
    'NON_COMPLIANT',
    NOW()
);

-- ==========================================================
-- 22. SAMPLE PROTECTED RESOURCES
-- ==========================================================

INSERT INTO resources (
    resource_code,
    resource_name,
    department_id,
    sensitivity
)
VALUES
(
    'RES-SEC-001',
    'Security Intelligence Repository',
    (SELECT department_id FROM departments
     WHERE department_name = 'security'),
    'RESTRICTED'
),
(
    'RES-OPS-001',
    'Operations Management Portal',
    (SELECT department_id FROM departments
     WHERE department_name = 'operations'),
    'INTERNAL'
),
(
    'RES-FIN-001',
    'Financial Reporting Database',
    (SELECT department_id FROM departments
     WHERE department_name = 'finance'),
    'CONFIDENTIAL'
);

-- ==========================================================
-- 23. SAMPLE ACCESS POLICIES
-- ==========================================================

INSERT INTO access_policies (
    policy_code,
    resource_id,
    minimum_authentication,
    require_mfa,
    require_compliant_device,
    require_managed_device,
    require_same_department,
    maximum_risk,
    maximum_session_minutes
)
VALUES
(
    'POL-SEC-001',
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-SEC-001'),
    'MFA',
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    40,
    15
),
(
    'POL-OPS-001',
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-OPS-001'),
    'MFA',
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    50,
    30
),
(
    'POL-FIN-001',
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-FIN-001'),
    'PHISHING_RESISTANT',
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    20,
    10
);

INSERT INTO policy_allowed_roles (policy_id, role_id)
SELECT
    p.policy_id,
    r.role_id
FROM (
    VALUES
        ('POL-SEC-001', 'SECURITY_ANALYST'),
        ('POL-SEC-001', 'ADMINISTRATOR'),
        ('POL-OPS-001', 'EMPLOYEE'),
        ('POL-OPS-001', 'ADMINISTRATOR'),
        ('POL-FIN-001', 'ADMINISTRATOR')
) AS mapping(policy_code, role_name)
JOIN access_policies p
    ON p.policy_code = mapping.policy_code
JOIN roles r
    ON r.role_name = mapping.role_name;

INSERT INTO policy_allowed_actions (policy_id, action)
SELECT
    p.policy_id,
    mapping.action
FROM (
    VALUES
        ('POL-SEC-001', 'READ'::access_action),
        ('POL-SEC-001', 'EXECUTE'::access_action),
        ('POL-OPS-001', 'READ'::access_action),
        ('POL-OPS-001', 'WRITE'::access_action),
        ('POL-FIN-001', 'READ'::access_action)
) AS mapping(policy_code, action)
JOIN access_policies p
    ON p.policy_code = mapping.policy_code;

-- ==========================================================
-- 24. AUTHENTICATION HISTORY
-- ==========================================================

INSERT INTO authentication_events (
    identity_id,
    authentication_level,
    success,
    mfa_completed,
    source_ip
)
VALUES
(
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    'PHISHING_RESISTANT',
    TRUE,
    TRUE,
    '192.0.2.10'
),
(
    (SELECT identity_id FROM identities
     WHERE username = 'operations.employee'),
    'MFA',
    TRUE,
    TRUE,
    '192.0.2.20'
),
(
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    'PASSWORD',
    FALSE,
    FALSE,
    '198.51.100.10'
);

-- ==========================================================
-- 25. SAMPLE ACCESS REQUESTS
-- ==========================================================

INSERT INTO access_requests (
    identity_id,
    device_id,
    resource_id,
    requested_action,
    source_ip,
    location_code,
    base_risk,
    known_network,
    impossible_travel,
    suspicious_behavior
)
VALUES
(
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    (SELECT device_id FROM devices
     WHERE device_name = 'Security Workstation'),
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-SEC-001'),
    'READ',
    '192.0.2.10',
    'LUCKNOW',
    10,
    TRUE,
    FALSE,
    FALSE
),
(
    (SELECT identity_id FROM identities
     WHERE username = 'operations.employee'),
    (SELECT device_id FROM devices
     WHERE device_name = 'Operations Laptop'),
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-SEC-001'),
    'READ',
    '192.0.2.20',
    'LUCKNOW',
    10,
    TRUE,
    FALSE,
    FALSE
),
(
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    (SELECT device_id FROM devices
     WHERE device_name = 'Security Workstation'),
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-SEC-001'),
    'READ',
    '198.51.100.10',
    'UNKNOWN',
    70,
    FALSE,
    TRUE,
    TRUE
),
(
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    (SELECT device_id FROM devices
     WHERE device_name = 'Unmanaged Test Device'),
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-SEC-001'),
    'READ',
    '192.0.2.10',
    'LUCKNOW',
    10,
    TRUE,
    FALSE,
    FALSE
),
(
    (SELECT identity_id FROM identities
     WHERE username = 'security.analyst'),
    (SELECT device_id FROM devices
     WHERE device_name = 'Security Workstation'),
    (SELECT resource_id FROM resources
     WHERE resource_code = 'RES-SEC-001'),
    'DELETE',
    '192.0.2.10',
    'LUCKNOW',
    10,
    TRUE,
    FALSE,
    FALSE
);

-- ==========================================================
-- 26. PROCESS REQUESTS
-- ==========================================================

-- Each request is independently evaluated.
-- A request must be evaluated before a grant is issued.

DO $$
DECLARE
    current_request RECORD;
BEGIN
    FOR current_request IN
        SELECT request_id
        FROM access_requests
        ORDER BY request_id
    LOOP
        PERFORM *
        FROM evaluate_access(current_request.request_id);
    END LOOP;
END;
$$;

-- ==========================================================
-- 27. ISSUE GRANTS FOR ALLOWED REQUESTS
-- ==========================================================

DO $$
DECLARE
    current_evaluation RECORD;
BEGIN
    FOR current_evaluation IN
        SELECT evaluation_id
        FROM access_evaluations
        WHERE decision = 'ALLOW'
    LOOP
        CALL issue_access_grant(
            current_evaluation.evaluation_id
        );
    END LOOP;
END;
$$;

-- ==========================================================
-- 28. RETRIEVAL AND VALIDATION QUERIES
-- ==========================================================

-- Identity and role assignments.

SELECT
    i.username,
    i.status,
    d.department_name,
    r.role_name
FROM identities i
JOIN departments d
    ON d.department_id = i.department_id
LEFT JOIN identity_roles ir
    ON ir.identity_id = i.identity_id
LEFT JOIN roles r
    ON r.role_id = ir.role_id
ORDER BY i.username;

-- Device trust inventory.

SELECT
    i.username,
    dv.device_name,
    dv.managed,
    dv.status,
    dv.last_verified_at
FROM devices dv
JOIN identities i
    ON i.identity_id = dv.owner_identity_id
ORDER BY i.username;

-- Complete policy evaluation report.

SELECT *
FROM access_decision_report
ORDER BY evaluated_at DESC;

-- ==========================================================
-- 29. AGGREGATION AND SECURITY REPORTING
-- ==========================================================

SELECT
    decision,
    COUNT(*) AS total_requests,
    ROUND(AVG(calculated_risk), 2) AS average_risk
FROM access_evaluations
GROUP BY decision
ORDER BY decision;

-- Requests denied by reason.

SELECT
    decision_reason,
    COUNT(*) AS occurrences
FROM access_evaluations
WHERE decision = 'DENY'
GROUP BY decision_reason
ORDER BY occurrences DESC;

-- Identity-level access statistics.

SELECT
    i.username,
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (
        WHERE ae.decision = 'ALLOW'
    ) AS allowed,
    COUNT(*) FILTER (
        WHERE ae.decision = 'DENY'
    ) AS denied,
    COUNT(*) FILTER (
        WHERE ae.decision = 'STEP_UP'
    ) AS step_up
FROM access_requests ar
JOIN identities i
    ON i.identity_id = ar.identity_id
JOIN access_evaluations ae
    ON ae.request_id = ar.request_id
GROUP BY i.username
ORDER BY total_requests DESC;

-- ==========================================================
-- 30. GRANT ELIGIBILITY AND VALIDATION
-- ==========================================================

SELECT
    grant_id,
    identity_id,
    resource_id,
    permitted_action,
    status,
    issued_at,
    expires_at
FROM active_grant_report;

-- Verify an existing grant using its exact scope.

SELECT validate_access_grant(
    g.grant_id,
    g.identity_id,
    g.device_id,
    g.resource_id,
    g.permitted_action
) AS grant_is_valid
FROM access_grants g;

-- ==========================================================
-- 31. CTE-BASED RISK MONITORING
-- ==========================================================

WITH high_risk_requests AS (
    SELECT
        ar.request_id,
        i.username,
        r.resource_name,
        ae.calculated_risk,
        ae.decision,
        ae.decision_reason
    FROM access_requests ar
    JOIN identities i
        ON i.identity_id = ar.identity_id
    JOIN resources r
        ON r.resource_id = ar.resource_id
    JOIN access_evaluations ae
        ON ae.request_id = ar.request_id
    WHERE ae.calculated_risk >= 40
)
SELECT *
FROM high_risk_requests
ORDER BY calculated_risk DESC;

-- ==========================================================
-- 32. TRANSACTIONAL GRANT REVOCATION EXAMPLE
-- ==========================================================

DO $$
DECLARE
    selected_grant UUID;
BEGIN
    SELECT grant_id
    INTO selected_grant
    FROM access_grants
    WHERE status = 'ACTIVE'
    ORDER BY issued_at
    LIMIT 1;

    IF selected_grant IS NOT NULL THEN
        CALL revoke_access_grant(selected_grant);
    END IF;
END;
$$;

-- ==========================================================
-- 33. EXPIRED GRANT MAINTENANCE
-- ==========================================================

UPDATE access_grants
SET status = 'EXPIRED'
WHERE status = 'ACTIVE'
  AND expires_at <= NOW();

-- ==========================================================
-- 34. AUDIT REPORT
-- ==========================================================

SELECT
    ae.event_type,
    i.username,
    d.device_name,
    r.resource_name,
    ae.event_description,
    ae.occurred_at
FROM audit_events ae
LEFT JOIN identities i
    ON i.identity_id = ae.identity_id
LEFT JOIN devices d
    ON d.device_id = ae.device_id
LEFT JOIN resources r
    ON r.resource_id = ae.resource_id
ORDER BY ae.occurred_at DESC;

-- ==========================================================
-- 35. PERFORMANCE ANALYSIS
-- ==========================================================

-- Representative query for index inspection.

EXPLAIN ANALYZE
SELECT
    ae.evaluation_id,
    ae.decision,
    ae.calculated_risk
FROM access_evaluations ae
WHERE ae.decision = 'DENY'
ORDER BY ae.evaluated_at DESC;

-- ==========================================================
-- 36. DATABASE SECURITY BOUNDARY
-- ==========================================================

/*
 * Production controls:
 *
 * 1. The application role should not own this schema.
 * 2. Use a separate migration owner.
 * 3. Grant EXECUTE on approved functions and procedures.
 * 4. Restrict direct INSERT/UPDATE/DELETE on grants and audits.
 * 5. Enable row-level security where tenant isolation applies.
 * 6. Store authentication secrets outside this database.
 * 7. Hash device fingerprints using a trusted application layer.
 * 8. Protect audit storage against unauthorized modification.
 * 9. Use TLS and database connection authentication.
 * 10. Review SECURITY DEFINER functions before deployment.
 */

COMMIT;
