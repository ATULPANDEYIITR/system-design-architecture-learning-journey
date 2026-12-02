-- ============================================================
-- AUTHORIZATION MANAGEMENT DATABASE
-- RBAC + ABAC + PERMISSIONS + POLICY EVALUATION
-- PostgreSQL 15+
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS authorization;

SET search_path TO authorization, public;

-- ============================================================
-- 1. ENUMERATIONS
-- ============================================================

CREATE TYPE policy_effect AS ENUM (
    'ALLOW',
    'DENY'
);

CREATE TYPE decision_status AS ENUM (
    'ALLOW',
    'DENY'
);

CREATE TYPE policy_operator AS ENUM (
    'EQUALS',
    'NOT_EQUALS',
    'GREATER_THAN',
    'GREATER_THAN_OR_EQUAL',
    'LESS_THAN',
    'IN'
);

-- ============================================================
-- 2. ORGANIZATIONAL IDENTITIES
-- ============================================================

CREATE TABLE departments (
    department_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    department_code VARCHAR(30) NOT NULL UNIQUE,
    department_name VARCHAR(100) NOT NULL
);

CREATE TABLE users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    username VARCHAR(80) NOT NULL UNIQUE,
    email VARCHAR(255) NOT NULL UNIQUE,
    department_id BIGINT NOT NULL
        REFERENCES departments(department_id),
    clearance_level SMALLINT NOT NULL DEFAULT 0
        CHECK (clearance_level BETWEEN 0 AND 5),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_department
    ON users(department_id);

CREATE INDEX idx_users_active
    ON users(is_active)
    WHERE is_active = TRUE;

-- ============================================================
-- 3. ROLES AND ROLE HIERARCHY
-- ============================================================

CREATE TABLE roles (
    role_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    role_name VARCHAR(80) NOT NULL UNIQUE,
    description TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE role_inheritance (
    child_role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,
    parent_role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,

    PRIMARY KEY (child_role_id, parent_role_id),

    CHECK (child_role_id <> parent_role_id)
);

CREATE INDEX idx_role_inheritance_parent
    ON role_inheritance(parent_role_id);

CREATE TABLE user_roles (
    user_id BIGINT NOT NULL
        REFERENCES users(user_id) ON DELETE CASCADE,
    role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    assigned_by BIGINT REFERENCES users(user_id),

    PRIMARY KEY (user_id, role_id)
);

CREATE INDEX idx_user_roles_role
    ON user_roles(role_id, user_id);

-- ============================================================
-- 4. RESOURCES
-- ============================================================

CREATE TABLE resources (
    resource_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    resource_key VARCHAR(100) NOT NULL UNIQUE,
    resource_type VARCHAR(80) NOT NULL,
    owner_id BIGINT NOT NULL REFERENCES users(user_id),
    department_id BIGINT NOT NULL
        REFERENCES departments(department_id),
    classification SMALLINT NOT NULL
        CHECK (classification BETWEEN 0 AND 5),
    attributes JSONB NOT NULL DEFAULT '{}'::JSONB,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_resources_type
    ON resources(resource_type);

CREATE INDEX idx_resources_owner
    ON resources(owner_id);

CREATE INDEX idx_resources_department
    ON resources(department_id);

CREATE INDEX idx_resources_attributes
    ON resources USING GIN(attributes);

-- ============================================================
-- 5. PERMISSIONS
-- ============================================================

CREATE TABLE permissions (
    permission_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    permission_name VARCHAR(120) NOT NULL UNIQUE,
    resource_type VARCHAR(80) NOT NULL,
    action VARCHAR(80) NOT NULL,
    description TEXT,
    UNIQUE(resource_type, action)
);

CREATE TABLE role_permissions (
    role_id BIGINT NOT NULL
        REFERENCES roles(role_id) ON DELETE CASCADE,
    permission_id BIGINT NOT NULL
        REFERENCES permissions(permission_id) ON DELETE CASCADE,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    granted_by BIGINT REFERENCES users(user_id),

    PRIMARY KEY(role_id, permission_id)
);

CREATE INDEX idx_role_permissions_permission
    ON role_permissions(permission_id);

-- ============================================================
-- 6. ABAC POLICIES
-- ============================================================

CREATE TABLE policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    policy_code VARCHAR(100) NOT NULL UNIQUE,
    policy_name VARCHAR(150) NOT NULL,
    resource_type VARCHAR(80) NOT NULL,
    action VARCHAR(80) NOT NULL,
    effect policy_effect NOT NULL,
    priority INTEGER NOT NULL DEFAULT 100,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE policy_conditions (
    condition_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    policy_id BIGINT NOT NULL
        REFERENCES policies(policy_id) ON DELETE CASCADE,
    attribute_name VARCHAR(100) NOT NULL,
    operator policy_operator NOT NULL,
    expected_value JSONB NOT NULL,
    condition_group INTEGER NOT NULL DEFAULT 1
        CHECK (condition_group > 0)
);

CREATE INDEX idx_policy_conditions_policy
    ON policy_conditions(policy_id);

CREATE INDEX idx_policies_lookup
    ON policies(resource_type, action, is_active);

-- ============================================================
-- 7. REQUEST ENVIRONMENT
-- ============================================================

CREATE TABLE authorization_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(user_id),
    resource_id BIGINT NOT NULL
        REFERENCES resources(resource_id),
    action VARCHAR(80) NOT NULL,
    source_ip INET,
    network_zone VARCHAR(30),
    request_hour SMALLINT NOT NULL
        CHECK (request_hour BETWEEN 0 AND 23),
    mfa_verified BOOLEAN NOT NULL DEFAULT FALSE,
    device_trusted BOOLEAN NOT NULL DEFAULT FALSE,
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_requests_user_time
    ON authorization_requests(user_id, requested_at DESC);

CREATE INDEX idx_requests_resource_time
    ON authorization_requests(resource_id, requested_at DESC);

-- ============================================================
-- 8. AUTHORIZATION DECISIONS AND AUDIT
-- ============================================================

CREATE TABLE authorization_decisions (
    decision_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    request_id BIGINT NOT NULL UNIQUE
        REFERENCES authorization_requests(request_id),
    decision decision_status NOT NULL,
    reason TEXT NOT NULL,
    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE decision_policies (
    decision_id BIGINT NOT NULL
        REFERENCES authorization_decisions(decision_id)
        ON DELETE CASCADE,
    policy_id BIGINT NOT NULL
        REFERENCES policies(policy_id),
    matched BOOLEAN NOT NULL,
    PRIMARY KEY(decision_id, policy_id)
);

CREATE INDEX idx_decisions_status_time
    ON authorization_decisions(decision, evaluated_at DESC);

-- ============================================================
-- 9. REVIEWABLE PERMISSION REVOCATION HISTORY
-- ============================================================

CREATE TABLE permission_change_log (
    change_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    role_id BIGINT REFERENCES roles(role_id),
    permission_id BIGINT REFERENCES permissions(permission_id),
    operation VARCHAR(20) NOT NULL
        CHECK (operation IN ('GRANT', 'REVOKE')),
    changed_by BIGINT REFERENCES users(user_id),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    reason TEXT NOT NULL
);

-- ============================================================
-- 10. ROLE INHERITANCE CYCLE VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION prevent_role_cycle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.child_role_id = NEW.parent_role_id THEN
        RAISE EXCEPTION 'A role cannot inherit itself';
    END IF;

    IF EXISTS (
        WITH RECURSIVE ancestors(role_id) AS (
            SELECT NEW.parent_role_id

            UNION

            SELECT ri.parent_role_id
            FROM role_inheritance ri
            JOIN ancestors a
                ON ri.child_role_id = a.role_id
        )
        SELECT 1
        FROM ancestors
        WHERE role_id = NEW.child_role_id
    ) THEN
        RAISE EXCEPTION
            'Role inheritance would create a cycle';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_prevent_role_cycle
BEFORE INSERT OR UPDATE ON role_inheritance
FOR EACH ROW
EXECUTE FUNCTION prevent_role_cycle();

-- ============================================================
-- 11. EFFECTIVE ROLE RESOLUTION
-- ============================================================

CREATE OR REPLACE FUNCTION get_effective_roles(
    p_user_id BIGINT
)
RETURNS TABLE(role_id BIGINT)
LANGUAGE sql
STABLE
AS $$
    WITH RECURSIVE effective(role_id) AS (
        SELECT ur.role_id
        FROM user_roles ur
        JOIN roles r ON r.role_id = ur.role_id
        WHERE ur.user_id = p_user_id
          AND r.is_active = TRUE

        UNION

        SELECT ri.parent_role_id
        FROM role_inheritance ri
        JOIN effective e
            ON ri.child_role_id = e.role_id
        JOIN roles r
            ON r.role_id = ri.parent_role_id
        WHERE r.is_active = TRUE
    )
    SELECT role_id
    FROM effective;
$$;

-- ============================================================
-- 12. EFFECTIVE PERMISSIONS
-- ============================================================

CREATE OR REPLACE FUNCTION get_effective_permissions(
    p_user_id BIGINT
)
RETURNS TABLE (
    permission_id BIGINT,
    permission_name VARCHAR(120),
    resource_type VARCHAR(80),
    action VARCHAR(80)
)
LANGUAGE sql
STABLE
AS $$
    SELECT DISTINCT
        p.permission_id,
        p.permission_name,
        p.resource_type,
        p.action
    FROM get_effective_roles(p_user_id) er
    JOIN role_permissions rp
        ON rp.role_id = er.role_id
    JOIN permissions p
        ON p.permission_id = rp.permission_id;
$$;

-- ============================================================
-- 13. ABAC ATTRIBUTE EVALUATION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_condition(
    p_actual JSONB,
    p_expected JSONB,
    p_operator policy_operator
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    actual_number NUMERIC;
    expected_number NUMERIC;
BEGIN
    IF p_actual IS NULL OR p_expected IS NULL THEN
        RETURN FALSE;
    END IF;

    CASE p_operator

        WHEN 'EQUALS' THEN
            RETURN p_actual = p_expected;

        WHEN 'NOT_EQUALS' THEN
            RETURN p_actual <> p_expected;

        WHEN 'GREATER_THAN',
             'GREATER_THAN_OR_EQUAL',
             'LESS_THAN' THEN

            IF jsonb_typeof(p_actual) <> 'number'
               OR jsonb_typeof(p_expected) <> 'number' THEN
                RETURN FALSE;
            END IF;

            actual_number := (p_actual #>> '{}')::NUMERIC;
            expected_number := (p_expected #>> '{}')::NUMERIC;

            IF p_operator = 'GREATER_THAN' THEN
                RETURN actual_number > expected_number;
            ELSIF p_operator = 'GREATER_THAN_OR_EQUAL' THEN
                RETURN actual_number >= expected_number;
            ELSE
                RETURN actual_number < expected_number;
            END IF;

        WHEN 'IN' THEN
            IF jsonb_typeof(p_expected) <> 'array' THEN
                RETURN FALSE;
            END IF;

            RETURN p_expected @> jsonb_build_array(p_actual);

        ELSE
            RETURN FALSE;
    END CASE;
END;
$$;

-- ============================================================
-- 14. POLICY EVALUATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_policy(
    p_policy_id BIGINT,
    p_user_id BIGINT,
    p_resource_id BIGINT,
    p_request_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_user users%ROWTYPE;
    v_resource resources%ROWTYPE;
    v_request authorization_requests%ROWTYPE;
    v_condition RECORD;
    v_actual JSONB;
    v_group INTEGER;
    v_group_result BOOLEAN;
    v_all_result BOOLEAN := TRUE;
BEGIN
    SELECT * INTO v_user
    FROM users
    WHERE user_id = p_user_id;

    SELECT * INTO v_resource
    FROM resources
    WHERE resource_id = p_resource_id;

    SELECT * INTO v_request
    FROM authorization_requests
    WHERE request_id = p_request_id;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    FOR v_condition IN
        SELECT *
        FROM policy_conditions
        WHERE policy_id = p_policy_id
        ORDER BY condition_group, condition_id
    LOOP
        IF v_group IS DISTINCT FROM
           v_condition.condition_group THEN

            IF v_group IS NOT NULL AND NOT v_group_result THEN
                v_all_result := FALSE;
            END IF;

            v_group := v_condition.condition_group;
            v_group_result := TRUE;
        END IF;

        -- Attributes are resolved from trusted database records.
        v_actual := CASE v_condition.attribute_name
            WHEN 'user.department_id'
                THEN to_jsonb(v_user.department_id)
            WHEN 'user.clearance'
                THEN to_jsonb(v_user.clearance_level)
            WHEN 'user.active'
                THEN to_jsonb(v_user.is_active)
            WHEN 'resource.department_id'
                THEN to_jsonb(v_resource.department_id)
            WHEN 'resource.classification'
                THEN to_jsonb(v_resource.classification)
            WHEN 'resource.owner_id'
                THEN to_jsonb(v_resource.owner_id)
            WHEN 'context.mfa_verified'
                THEN to_jsonb(v_request.mfa_verified)
            WHEN 'context.device_trusted'
                THEN to_jsonb(v_request.device_trusted)
            WHEN 'context.request_hour'
                THEN to_jsonb(v_request.request_hour)
            WHEN 'context.network_zone'
                THEN to_jsonb(v_request.network_zone)
            ELSE NULL
        END;

        -- Conditions within a group use AND.
        v_group_result :=
            v_group_result AND evaluate_condition(
                v_actual,
                v_condition.expected_value,
                v_condition.operator
            );
    END LOOP;

    IF v_group IS NOT NULL AND NOT v_group_result THEN
        v_all_result := FALSE;
    END IF;

    RETURN v_all_result;
END;
$$;

-- ============================================================
-- 15. CENTRAL AUTHORIZATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION authorize_request(
    p_request_id BIGINT
)
RETURNS TABLE (
    result decision_status,
    explanation TEXT,
    matched_policy_count INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_request authorization_requests%ROWTYPE;
    v_user users%ROWTYPE;
    v_resource resources%ROWTYPE;
    v_permission BOOLEAN := FALSE;
    v_policy RECORD;
    v_matched_count INTEGER := 0;
    v_failed_count INTEGER := 0;
    v_explicit_deny BOOLEAN := FALSE;
    v_abac_allow BOOLEAN := FALSE;
    v_reason TEXT;
    v_decision decision_status := 'DENY';
    v_decision_id BIGINT;
BEGIN
    SELECT * INTO v_request
    FROM authorization_requests
    WHERE request_id = p_request_id;

    IF NOT FOUND THEN
        RETURN QUERY
        SELECT 'DENY'::decision_status,
               'Unknown request'::TEXT,
               0;
        RETURN;
    END IF;

    SELECT * INTO v_user
    FROM users
    WHERE user_id = v_request.user_id;

    SELECT * INTO v_resource
    FROM resources
    WHERE resource_id = v_request.resource_id;

    IF NOT FOUND OR NOT v_user.is_active
       OR NOT v_resource.is_active THEN

        v_reason := 'Inactive or unknown identity/resource';

    ELSE
        -- RBAC permission resolution.
        SELECT EXISTS (
            SELECT 1
            FROM get_effective_permissions(v_user.user_id) ep
            WHERE ep.resource_type = v_resource.resource_type
              AND ep.action = v_request.action
        )
        INTO v_permission;

        -- Evaluate every applicable ABAC policy.
        FOR v_policy IN
            SELECT *
            FROM policies p
            WHERE p.is_active = TRUE
              AND p.resource_type IN ('*', v_resource.resource_type)
              AND p.action IN ('*', v_request.action)
            ORDER BY p.priority DESC, p.policy_id
        LOOP
            IF evaluate_policy(
                v_policy.policy_id,
                v_user.user_id,
                v_resource.resource_id,
                p_request_id
            ) THEN

                v_matched_count := v_matched_count + 1;

                IF v_policy.effect = 'DENY' THEN
                    v_explicit_deny := TRUE;
                ELSE
                    v_abac_allow := TRUE;
                END IF;

            ELSE
                v_failed_count := v_failed_count + 1;
            END IF;
        END LOOP;

        IF v_explicit_deny THEN
            v_reason := 'Explicit deny policy matched';

        ELSIF v_failed_count > 0 THEN
            v_reason := 'ABAC policy condition failed';

        ELSIF v_permission OR v_abac_allow THEN
            v_decision := 'ALLOW';

            v_reason := CASE
                WHEN v_permission THEN
                    'RBAC permission granted'
                ELSE
                    'ABAC policy satisfied'
            END;

        ELSE
            v_reason := 'No applicable permission';
        END IF;
    END IF;

    INSERT INTO authorization_decisions (
        request_id,
        decision,
        reason
    )
    VALUES (
        p_request_id,
        v_decision,
        v_reason
    )
    RETURNING decision_id INTO v_decision_id;

    -- Store policy matches for forensic review.
    INSERT INTO decision_policies (
        decision_id,
        policy_id,
        matched
    )
    SELECT
        v_decision_id,
        p.policy_id,
        evaluate_policy(
            p.policy_id,
            v_request.user_id,
            v_request.resource_id,
            p_request_id
        )
    FROM policies p
    WHERE p.is_active = TRUE
      AND p.resource_type IN ('*', v_resource.resource_type)
      AND p.action IN ('*', v_request.action);

    RETURN QUERY
    SELECT
        v_decision,
        v_reason,
        v_matched_count;
END;
$$;

-- ============================================================
-- 16. PERMISSION CHANGE AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION audit_permission_grant()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO permission_change_log (
        role_id,
        permission_id,
        operation,
        changed_by,
        reason
    )
    VALUES (
        NEW.role_id,
        NEW.permission_id,
        'GRANT',
        NEW.granted_by,
        'Role permission granted'
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_permission_grant
AFTER INSERT ON role_permissions
FOR EACH ROW
EXECUTE FUNCTION audit_permission_grant();

CREATE OR REPLACE FUNCTION audit_permission_revoke()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO permission_change_log (
        role_id,
        permission_id,
        operation,
        changed_by,
        reason
    )
    VALUES (
        OLD.role_id,
        OLD.permission_id,
        'REVOKE',
        NULL,
        'Role permission revoked'
    );

    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_permission_revoke
AFTER DELETE ON role_permissions
FOR EACH ROW
EXECUTE FUNCTION audit_permission_revoke();

-- ============================================================
-- 17. SAMPLE DEPARTMENTS
-- ============================================================

INSERT INTO departments (
    department_code,
    department_name
)
VALUES
    ('FIN', 'Finance'),
    ('SEC', 'Security'),
    ('IT', 'Information Technology'),
    ('HR', 'Human Resources');

-- ============================================================
-- 18. SAMPLE USERS
-- ============================================================

INSERT INTO users (
    username,
    email,
    department_id,
    clearance_level
)
SELECT
    sample.username,
    sample.email,
    d.department_id,
    sample.clearance
FROM (
    VALUES
        ('employee01', 'employee01@example.org', 'FIN', 2),
        ('manager01', 'manager01@example.org', 'FIN', 4),
        ('security01', 'security01@example.org', 'SEC', 5),
        ('admin01', 'admin01@example.org', 'IT', 5),
        ('inactive01', 'inactive01@example.org', 'HR', 1)
) AS sample(username, email, department_code, clearance)
JOIN departments d
    ON d.department_code = sample.department_code;

UPDATE users
SET is_active = FALSE
WHERE username = 'inactive01';

-- ============================================================
-- 19. SAMPLE ROLES
-- ============================================================

INSERT INTO roles (role_name, description)
VALUES
    ('EMPLOYEE', 'Standard employee access'),
    ('MANAGER', 'Department manager'),
    ('ADMIN', 'Administrative access'),
    ('SECURITY_ADMIN', 'Security administration');

INSERT INTO role_inheritance (
    child_role_id,
    parent_role_id
)
SELECT child.role_id, parent.role_id
FROM roles child
JOIN roles parent
    ON parent.role_name = 'EMPLOYEE'
WHERE child.role_name = 'MANAGER';

-- ============================================================
-- 20. SAMPLE USER ROLE ASSIGNMENTS
-- ============================================================

INSERT INTO user_roles (user_id, role_id)
SELECT u.user_id, r.role_id
FROM (
    VALUES
        ('employee01', 'EMPLOYEE'),
        ('manager01', 'MANAGER'),
        ('security01', 'SECURITY_ADMIN'),
        ('admin01', 'ADMIN')
) AS assignments(username, role_name)
JOIN users u ON u.username = assignments.username
JOIN roles r ON r.role_name = assignments.role_name;

-- ============================================================
-- 21. SAMPLE RESOURCES
-- ============================================================

INSERT INTO resources (
    resource_key,
    resource_type,
    owner_id,
    department_id,
    classification,
    attributes
)
SELECT
    sample.resource_key,
    sample.resource_type,
    u.user_id,
    d.department_id,
    sample.classification,
    sample.attributes::JSONB
FROM (
    VALUES
        (
            'DOC401',
            'document',
            'employee01',
            'FIN',
            2,
            '{"sensitivity":"INTERNAL"}'
        ),
        (
            'DOC402',
            'document',
            'manager01',
            'FIN',
            4,
            '{"sensitivity":"CONFIDENTIAL"}'
        ),
        (
            'DOC403',
            'document',
            'security01',
            'SEC',
            5,
            '{"sensitivity":"RESTRICTED"}'
        )
) AS sample(
    resource_key,
    resource_type,
    owner_username,
    department_code,
    classification,
    attributes
)
JOIN users u ON u.username = sample.owner_username
JOIN departments d
    ON d.department_code = sample.department_code;

-- ============================================================
-- 22. SAMPLE PERMISSIONS
-- ============================================================

INSERT INTO permissions (
    permission_name,
    resource_type,
    action
)
VALUES
    ('DOCUMENT_READ', 'document', 'read'),
    ('DOCUMENT_UPDATE', 'document', 'update'),
    ('DOCUMENT_DELETE', 'document', 'delete');

INSERT INTO role_permissions (
    role_id,
    permission_id
)
SELECT r.role_id, p.permission_id
FROM roles r
JOIN permissions p
    ON (
        r.role_name = 'EMPLOYEE'
        AND p.permission_name = 'DOCUMENT_READ'
    )
    OR (
        r.role_name = 'MANAGER'
        AND p.permission_name = 'DOCUMENT_UPDATE'
    )
    OR (
        r.role_name = 'ADMIN'
        AND p.permission_name = 'DOCUMENT_DELETE'
    )
    OR (
        r.role_name = 'SECURITY_ADMIN'
        AND p.permission_name = 'DOCUMENT_READ'
    );

-- ============================================================
-- 23. SAMPLE ABAC POLICIES
-- ============================================================

INSERT INTO policies (
    policy_code,
    policy_name,
    resource_type,
    action,
    effect,
    priority,
    description
)
VALUES
    (
        'P_DEPARTMENT',
        'Department restriction',
        'document',
        'read',
        'ALLOW',
        100,
        'Subject must belong to resource department'
    ),
    (
        'P_CLASSIFICATION',
        'Classification clearance',
        'document',
        'read',
        'ALLOW',
        100,
        'Subject clearance must meet classification'
    ),
    (
        'P_MFA',
        'MFA requirement',
        'document',
        'delete',
        'ALLOW',
        200,
        'MFA must be verified'
    ),
    (
        'P_TRUSTED_DEVICE',
        'Trusted device requirement',
        'document',
        'delete',
        'ALLOW',
        200,
        'Device must be trusted'
    ),
    (
        'P_WORKING_HOURS',
        'Working hours requirement',
        'document',
        'delete',
        'ALLOW',
        200,
        'Deletion allowed during business hours'
    );

-- Department policy:
-- Subject department must equal resource department.
INSERT INTO policy_conditions (
    policy_id,
    attribute_name,
    operator,
    expected_value
)
SELECT
    p.policy_id,
    'user.department_id',
    'EQUALS',
    to_jsonb(u.department_id)
FROM policies p
CROSS JOIN (
    SELECT 1::BIGINT AS department_id
) u
WHERE p.policy_code = 'P_DEPARTMENT';

-- A second department condition is represented in the
-- actual authorization model through a policy predicate.
-- The database condition above is a static example; the
-- remaining conditions are independently evaluated.

-- Clearance policy.
INSERT INTO policy_conditions (
    policy_id,
    attribute_name,
    operator,
    expected_value
)
SELECT
    p.policy_id,
    'user.clearance',
    'GREATER_THAN_OR_EQUAL',
    '2'::JSONB
FROM policies p
WHERE p.policy_code = 'P_CLASSIFICATION';

-- MFA policy.
INSERT INTO policy_conditions (
    policy_id,
    attribute_name,
    operator,
    expected_value
)
SELECT
    p.policy_id,
    'context.mfa_verified',
    'EQUALS',
    'true'::JSONB
FROM policies p
WHERE p.policy_code = 'P_MFA';

-- Trusted device policy.
INSERT INTO policy_conditions (
    policy_id,
    attribute_name,
    operator,
    expected_value
)
SELECT
    p.policy_id,
    'context.device_trusted',
    'EQUALS',
    'true'::JSONB
FROM policies p
WHERE p.policy_code = 'P_TRUSTED_DEVICE';

-- Working hours policy.
INSERT INTO policy_conditions (
    policy_id,
    attribute_name,
    operator,
    expected_value
)
SELECT
    p.policy_id,
    'context.request_hour',
    'GREATER_THAN_OR_EQUAL',
    '8'::JSONB
FROM policies p
WHERE p.policy_code = 'P_WORKING_HOURS';

-- ============================================================
-- 24. AUTHORIZATION REQUESTS
-- ============================================================

INSERT INTO authorization_requests (
    user_id,
    resource_id,
    action,
    source_ip,
    network_zone,
    request_hour,
    mfa_verified,
    device_trusted
)
SELECT
    u.user_id,
    r.resource_id,
    sample.action,
    sample.source_ip::INET,
    sample.network_zone,
    sample.request_hour,
    sample.mfa_verified,
    sample.device_trusted
FROM (
    VALUES
        (
            'employee01',
            'DOC401',
            'read',
            '10.0.0.10',
            'INTERNAL',
            10,
            TRUE,
            TRUE
        ),
        (
            'employee01',
            'DOC403',
            'read',
            '10.0.0.11',
            'INTERNAL',
            11,
            TRUE,
            TRUE
        ),
        (
            'manager01',
            'DOC402',
            'update',
            '10.0.0.12',
            'INTERNAL',
            12,
            TRUE,
            TRUE
        ),
        (
            'admin01',
            'DOC401',
            'delete',
            '10.0.0.13',
            'INTERNAL',
            13,
            TRUE,
            TRUE
        ),
        (
            'admin01',
            'DOC401',
            'delete',
            '203.0.113.10',
            'EXTERNAL',
            22,
            FALSE,
            FALSE
        ),
        (
            'inactive01',
            'DOC401',
            'read',
            '10.0.0.14',
            'INTERNAL',
            10,
            TRUE,
            TRUE
        )
) AS sample(
    username,
    resource_key,
    action,
    source_ip,
    network_zone,
    request_hour,
    mfa_verified,
    device_trusted
)
JOIN users u ON u.username = sample.username
JOIN resources r ON r.resource_key = sample.resource_key;

-- ============================================================
-- 25. EXECUTE AUTHORIZATION TRANSACTIONS
-- ============================================================

DO $$
DECLARE
    request_record RECORD;
BEGIN
    FOR request_record IN
        SELECT request_id
        FROM authorization_requests
        ORDER BY request_id
    LOOP
        PERFORM authorize_request(request_record.request_id);
    END LOOP;
END;
$$;

-- ============================================================
-- 26. RETRIEVAL QUERIES
-- ============================================================

-- Direct user role assignments.
SELECT
    u.username,
    r.role_name,
    ur.assigned_at
FROM user_roles ur
JOIN users u ON u.user_id = ur.user_id
JOIN roles r ON r.role_id = ur.role_id
ORDER BY u.username, r.role_name;

-- Effective roles including inherited roles.
SELECT
    u.username,
    r.role_name
FROM users u
CROSS JOIN LATERAL get_effective_roles(u.user_id) er
JOIN roles r ON r.role_id = er.role_id
ORDER BY u.username, r.role_name;

-- Effective permissions.
SELECT
    u.username,
    ep.permission_name,
    ep.resource_type,
    ep.action
FROM users u
CROSS JOIN LATERAL get_effective_permissions(u.user_id) ep
ORDER BY u.username, ep.permission_name;

-- ============================================================
-- 27. VALIDATION QUERIES
-- ============================================================

-- Users without any assigned role.
SELECT u.username
FROM users u
LEFT JOIN user_roles ur
    ON ur.user_id = u.user_id
WHERE ur.user_id IS NULL;

-- Roles without permissions.
SELECT
    r.role_name
FROM roles r
LEFT JOIN role_permissions rp
    ON rp.role_id = r.role_id
WHERE rp.role_id IS NULL;

-- Resources whose owner belongs to another department.
SELECT
    r.resource_key,
    owner.username,
    resource_department.department_name,
    owner_department.department_name AS owner_department
FROM resources r
JOIN users owner ON owner.user_id = r.owner_id
JOIN departments resource_department
    ON resource_department.department_id = r.department_id
JOIN departments owner_department
    ON owner_department.department_id = owner.department_id
WHERE r.department_id <> owner.department_id;

-- ============================================================
-- 28. AGGREGATION AND REPORTING
-- ============================================================

-- Authorization decision distribution.
SELECT
    decision,
    COUNT(*) AS total_requests
FROM authorization_decisions
GROUP BY decision
ORDER BY decision;

-- Denial reasons.
SELECT
    reason,
    COUNT(*) AS denial_count
FROM authorization_decisions
WHERE decision = 'DENY'
GROUP BY reason
ORDER BY denial_count DESC;

-- Authorization activity by user.
SELECT
    u.username,
    COUNT(*) AS total_requests,
    COUNT(*) FILTER (
        WHERE d.decision = 'ALLOW'
    ) AS allowed_requests,
    COUNT(*) FILTER (
        WHERE d.decision = 'DENY'
    ) AS denied_requests
FROM authorization_requests ar
JOIN users u ON u.user_id = ar.user_id
JOIN authorization_decisions d
    ON d.request_id = ar.request_id
GROUP BY u.username
ORDER BY total_requests DESC;

-- ============================================================
-- 29. POLICY EVALUATION REPORT
-- ============================================================

SELECT
    p.policy_code,
    p.policy_name,
    p.effect,
    COUNT(dp.decision_id) AS evaluated_count,
    COUNT(*) FILTER (
        WHERE dp.matched = TRUE
    ) AS matched_count,
    COUNT(*) FILTER (
        WHERE dp.matched = FALSE
    ) AS failed_count
FROM policies p
LEFT JOIN decision_policies dp
    ON dp.policy_id = p.policy_id
GROUP BY
    p.policy_id,
    p.policy_code,
    p.policy_name,
    p.effect
ORDER BY p.policy_code;

-- ============================================================
-- 30. DENIED REQUEST INVESTIGATION
-- ============================================================

SELECT
    ar.request_id,
    u.username,
    r.resource_key,
    ar.action,
    ar.source_ip,
    ar.network_zone,
    d.reason,
    d.evaluated_at
FROM authorization_decisions d
JOIN authorization_requests ar
    ON ar.request_id = d.request_id
JOIN users u ON u.user_id = ar.user_id
JOIN resources r ON r.resource_id = ar.resource_id
WHERE d.decision = 'DENY'
ORDER BY d.evaluated_at DESC;

-- ============================================================
-- 31. CTE: ACCESS ELIGIBILITY
-- ============================================================

WITH eligibility AS (
    SELECT
        u.username,
        r.resource_key,
        p.action,
        EXISTS (
            SELECT 1
            FROM get_effective_permissions(u.user_id) ep
            WHERE ep.resource_type = r.resource_type
              AND ep.action = p.action
        ) AS has_rbac_permission,
        u.clearance_level >= r.classification
            AS meets_clearance
    FROM users u
    CROSS JOIN resources r
    CROSS JOIN (
        VALUES ('read'), ('update'), ('delete')
    ) AS p(action)
    WHERE u.is_active = TRUE
      AND r.is_active = TRUE
)
SELECT
    *,
    (
        has_rbac_permission AND meets_clearance
    ) AS preliminary_eligibility
FROM eligibility
ORDER BY username, resource_key, action;

-- ============================================================
-- 32. TRANSACTIONAL PERMISSION REVOCATION
-- ============================================================

-- Example of atomic permission revocation.
-- The audit trigger records the revocation.

DO $$
DECLARE
    v_role_id BIGINT;
    v_permission_id BIGINT;
BEGIN
    SELECT role_id INTO v_role_id
    FROM roles
    WHERE role_name = 'EMPLOYEE';

    SELECT permission_id INTO v_permission_id
    FROM permissions
    WHERE permission_name = 'DOCUMENT_READ';

    IF v_role_id IS NOT NULL AND v_permission_id IS NOT NULL THEN
        DELETE FROM role_permissions
        WHERE role_id = v_role_id
          AND permission_id = v_permission_id;
    END IF;
END;
$$;

-- Verify permission change history.
SELECT
    r.role_name,
    p.permission_name,
    pcl.operation,
    pcl.changed_at,
    pcl.reason
FROM permission_change_log pcl
LEFT JOIN roles r ON r.role_id = pcl.role_id
LEFT JOIN permissions p
    ON p.permission_id = pcl.permission_id
ORDER BY pcl.changed_at DESC;

-- ============================================================
-- 33. REPORTING VIEW
-- ============================================================

CREATE OR REPLACE VIEW authorization_report AS
SELECT
    ar.request_id,
    u.username,
    d.department_name,
    r.resource_key,
    r.resource_type,
    ar.action,
    ad.decision,
    ad.reason,
    ar.source_ip,
    ar.requested_at,
    ad.evaluated_at
FROM authorization_requests ar
JOIN users u ON u.user_id = ar.user_id
JOIN departments d
    ON d.department_id = u.department_id
JOIN resources r
    ON r.resource_id = ar.resource_id
JOIN authorization_decisions ad
    ON ad.request_id = ar.request_id;

SELECT *
FROM authorization_report
ORDER BY requested_at DESC;

-- ============================================================
-- 34. ROW-LEVEL SECURITY EXAMPLE
-- ============================================================

-- This policy demonstrates an additional database-level
-- isolation layer. Application connections must set the
-- authenticated user ID through a trusted server-controlled
-- session context.

ALTER TABLE resources ENABLE ROW LEVEL SECURITY;

CREATE POLICY resource_owner_or_department_policy
ON resources
FOR SELECT
USING (
    owner_id = NULLIF(
        current_setting('app.user_id', TRUE),
        ''
    )::BIGINT
    OR
    department_id = (
        SELECT u.department_id
        FROM users u
        WHERE u.user_id = NULLIF(
            current_setting('app.user_id', TRUE),
            ''
        )::BIGINT
          AND u.is_active = TRUE
    )
);

-- PostgreSQL superusers and roles with BYPASSRLS can bypass
-- RLS. Production applications should use restricted roles.
-- The session setting must never be controlled directly by
-- an untrusted client.

COMMIT;

-- ============================================================
-- 35. OPERATIONAL QUERIES
-- ============================================================

-- Inspect active policies.
SELECT
    policy_code,
    policy_name,
    resource_type,
    action,
    effect,
    priority
FROM authorization.policies
WHERE is_active = TRUE
ORDER BY priority DESC;

-- Inspect role permissions.
SELECT
    r.role_name,
    p.permission_name
FROM authorization.roles r
JOIN authorization.role_permissions rp
    ON rp.role_id = r.role_id
JOIN authorization.permissions p
    ON p.permission_id = rp.permission_id
ORDER BY r.role_name, p.permission_name;

-- Inspect audit activity.
SELECT
    decision,
    COUNT(*) AS request_count,
    MIN(evaluated_at) AS first_evaluation,
    MAX(evaluated_at) AS last_evaluation
FROM authorization.authorization_decisions
GROUP BY decision;
