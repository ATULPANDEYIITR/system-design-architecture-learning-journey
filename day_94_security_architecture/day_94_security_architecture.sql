-- ============================================================
-- API SECURITY MANAGEMENT DATABASE
-- PostgreSQL 15+
--
-- Capabilities:
-- API key registry
-- API key fingerprints
-- Key expiration and revocation
-- API consumers and permissions
-- Endpoint definitions
-- Rate-limit policies
-- Request validation records
-- Security audit events
-- Authentication and authorization decisions
-- Request aggregation and reporting
-- Transaction-safe request processing
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS api_security;

SET search_path TO api_security, public;


-- ============================================================
-- ENUM TYPES
-- ============================================================

CREATE TYPE credential_status AS ENUM (
    'ACTIVE',
    'REVOKED',
    'EXPIRED'
);

CREATE TYPE security_decision AS ENUM (
    'ALLOWED',
    'AUTHENTICATION_FAILED',
    'AUTHORIZATION_FAILED',
    'RATE_LIMITED',
    'VALIDATION_FAILED',
    'BLOCKED'
);

CREATE TYPE http_method AS ENUM (
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE'
);


-- ============================================================
-- API CONSUMERS
-- ============================================================

CREATE TABLE api_consumers (
    consumer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_name VARCHAR(120) NOT NULL UNIQUE,

    contact_email VARCHAR(254) NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_consumer_email
        CHECK (
            contact_email ~
            '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        )
);


-- ============================================================
-- API SCOPES
-- ============================================================

CREATE TABLE api_scopes (
    scope_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    scope_name VARCHAR(100) NOT NULL UNIQUE,

    description TEXT NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ============================================================
-- API CREDENTIALS
-- ============================================================

CREATE TABLE api_credentials (
    credential_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    consumer_id BIGINT NOT NULL
        REFERENCES api_consumers(consumer_id),

    key_fingerprint VARCHAR(128) NOT NULL UNIQUE,

    key_prefix VARCHAR(20) NOT NULL,

    status credential_status NOT NULL DEFAULT 'ACTIVE',

    issued_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    last_used_at TIMESTAMPTZ,

    CONSTRAINT valid_credential_expiry
        CHECK (
            expires_at IS NULL OR
            expires_at > issued_at
        ),

    CONSTRAINT valid_revocation_time
        CHECK (
            (status = 'REVOKED' AND revoked_at IS NOT NULL)
            OR
            (status <> 'REVOKED' AND revoked_at IS NULL)
        )
);


-- ============================================================
-- CREDENTIAL SCOPE ASSIGNMENTS
-- ============================================================

CREATE TABLE credential_scopes (
    credential_id BIGINT NOT NULL
        REFERENCES api_credentials(credential_id)
        ON DELETE CASCADE,

    scope_id BIGINT NOT NULL
        REFERENCES api_scopes(scope_id),

    PRIMARY KEY (credential_id, scope_id)
);


-- ============================================================
-- API ENDPOINTS
-- ============================================================

CREATE TABLE api_endpoints (
    endpoint_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    endpoint_path VARCHAR(255) NOT NULL,

    method http_method NOT NULL,

    required_scope_id BIGINT
        REFERENCES api_scopes(scope_id),

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(endpoint_path, method)
);


-- ============================================================
-- RATE LIMIT POLICIES
-- ============================================================

CREATE TABLE rate_limit_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(100) NOT NULL UNIQUE,

    requests_allowed INTEGER NOT NULL,

    window_seconds INTEGER NOT NULL,

    burst_capacity INTEGER NOT NULL,

    applies_per_consumer BOOLEAN NOT NULL DEFAULT TRUE,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT positive_request_limit
        CHECK (requests_allowed > 0),

    CONSTRAINT positive_window
        CHECK (window_seconds > 0),

    CONSTRAINT positive_burst
        CHECK (burst_capacity > 0)
);


-- ============================================================
-- ENDPOINT RATE LIMIT ASSIGNMENTS
-- ============================================================

CREATE TABLE endpoint_rate_limits (
    endpoint_id BIGINT PRIMARY KEY
        REFERENCES api_endpoints(endpoint_id),

    policy_id BIGINT NOT NULL
        REFERENCES rate_limit_policies(policy_id)
);


-- ============================================================
-- REQUEST VALIDATION RESULTS
-- ============================================================

CREATE TABLE validation_results (
    validation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    is_valid BOOLEAN NOT NULL,

    validation_rule VARCHAR(120) NOT NULL,

    error_code VARCHAR(80),

    details JSONB NOT NULL DEFAULT '{}'::JSONB,

    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_error_state
        CHECK (
            is_valid = FALSE OR error_code IS NULL
        )
);


-- ============================================================
-- API REQUEST LOG
-- ============================================================

CREATE TABLE api_requests (
    request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    credential_id BIGINT
        REFERENCES api_credentials(credential_id),

    endpoint_id BIGINT
        REFERENCES api_endpoints(endpoint_id),

    validation_id BIGINT
        REFERENCES validation_results(validation_id),

    source_ip INET,

    decision security_decision NOT NULL,

    http_status SMALLINT NOT NULL,

    response_time_ms INTEGER,

    request_size_bytes INTEGER,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_http_status
        CHECK (http_status BETWEEN 100 AND 599),

    CONSTRAINT valid_response_time
        CHECK (
            response_time_ms IS NULL OR
            response_time_ms >= 0
        ),

    CONSTRAINT valid_request_size
        CHECK (
            request_size_bytes IS NULL OR
            request_size_bytes >= 0
        )
);


-- ============================================================
-- SECURITY AUDIT EVENTS
-- ============================================================

CREATE TABLE security_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    credential_id BIGINT
        REFERENCES api_credentials(credential_id),

    consumer_id BIGINT
        REFERENCES api_consumers(consumer_id),

    event_type VARCHAR(100) NOT NULL,

    decision security_decision NOT NULL,

    source_ip INET,

    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ============================================================
-- INDEXES
-- ============================================================

CREATE INDEX idx_credentials_consumer
    ON api_credentials(consumer_id);

CREATE INDEX idx_credentials_active
    ON api_credentials(credential_id)
    WHERE status = 'ACTIVE';

CREATE INDEX idx_credentials_expiry
    ON api_credentials(expires_at)
    WHERE status = 'ACTIVE';

CREATE INDEX idx_api_requests_created
    ON api_requests(created_at DESC);

CREATE INDEX idx_api_requests_credential_time
    ON api_requests(credential_id, created_at DESC);

CREATE INDEX idx_api_requests_decision
    ON api_requests(decision, created_at DESC);

CREATE INDEX idx_audit_consumer_time
    ON security_audit(consumer_id, occurred_at DESC);

CREATE INDEX idx_audit_event
    ON security_audit(event_type, occurred_at DESC);

CREATE INDEX idx_validation_details
    ON validation_results USING GIN(details);


-- ============================================================
-- CREDENTIAL ELIGIBILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION is_credential_eligible(
    p_credential_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM api_credentials c
        JOIN api_consumers u
          ON u.consumer_id = c.consumer_id
        WHERE c.credential_id = p_credential_id
          AND c.status = 'ACTIVE'
          AND u.is_active = TRUE
          AND (
              c.expires_at IS NULL OR
              c.expires_at > NOW()
          )
    );
$$;


-- ============================================================
-- CREDENTIAL REVOCATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION revoke_api_credential(
    p_credential_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    affected INTEGER;
BEGIN

    UPDATE api_credentials
    SET
        status = 'REVOKED',
        revoked_at = NOW()
    WHERE credential_id = p_credential_id
      AND status = 'ACTIVE';

    GET DIAGNOSTICS affected = ROW_COUNT;

    IF affected = 1 THEN

        INSERT INTO security_audit (
            credential_id,
            event_type,
            decision,
            event_details
        )
        VALUES (
            p_credential_id,
            'CREDENTIAL_REVOKED',
            'BLOCKED',
            '{"reason":"Administrative revocation"}'::JSONB
        );

        RETURN TRUE;
    END IF;

    RETURN FALSE;
END;
$$;


-- ============================================================
-- AUTOMATIC EXPIRATION
-- ============================================================

CREATE OR REPLACE FUNCTION expire_api_credentials()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    affected INTEGER;
BEGIN

    UPDATE api_credentials
    SET status = 'EXPIRED'
    WHERE status = 'ACTIVE'
      AND expires_at <= NOW();

    GET DIAGNOSTICS affected = ROW_COUNT;

    RETURN affected;
END;
$$;


-- ============================================================
-- REQUEST VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_order_payload(
    p_payload JSONB
)
RETURNS TABLE (
    valid BOOLEAN,
    error_code TEXT,
    details JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_name TEXT;
    v_email TEXT;
    v_quantity INTEGER;
    v_quantity_numeric NUMERIC;
    v_item RECORD;
BEGIN

    IF jsonb_typeof(p_payload) <> 'object' THEN

        RETURN QUERY
        SELECT FALSE, 'INVALID_OBJECT'::TEXT,
               '{"message":"JSON object required"}'::JSONB;

        RETURN;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_payload) AS k(key)
        WHERE k.key NOT IN (
            'name',
            'email',
            'quantity'
        )
    ) THEN

        RETURN QUERY
        SELECT FALSE, 'UNKNOWN_FIELD'::TEXT,
               '{"message":"Unexpected field"}'::JSONB;

        RETURN;
    END IF;

    IF NOT (
        p_payload ? 'name' AND
        p_payload ? 'email' AND
        p_payload ? 'quantity'
    ) THEN

        RETURN QUERY
        SELECT FALSE, 'MISSING_FIELD'::TEXT,
               '{"message":"Required field missing"}'::JSONB;

        RETURN;
    END IF;

    IF jsonb_typeof(p_payload->'name') <> 'string'
       OR jsonb_typeof(p_payload->'email') <> 'string'
       OR jsonb_typeof(p_payload->'quantity') <> 'number'
    THEN

        RETURN QUERY
        SELECT FALSE, 'INVALID_FIELD_TYPE'::TEXT,
               '{"message":"Invalid field type"}'::JSONB;

        RETURN;
    END IF;

    v_name := p_payload->>'name';
    v_email := p_payload->>'email';

    v_quantity_numeric :=
        (p_payload->>'quantity')::NUMERIC;

    IF v_quantity_numeric <> trunc(v_quantity_numeric)
       OR v_quantity_numeric NOT BETWEEN 1 AND 1000
    THEN

        RETURN QUERY
        SELECT FALSE, 'INVALID_QUANTITY'::TEXT,
               '{"message":"Quantity must be an integer from 1 to 1000"}'::JSONB;

        RETURN;
    END IF;

    v_quantity := v_quantity_numeric::INTEGER;

    IF length(trim(v_name)) = 0
       OR length(v_name) > 100
    THEN

        RETURN QUERY
        SELECT FALSE, 'INVALID_NAME'::TEXT,
               '{"message":"Invalid name"}'::JSONB;

        RETURN;
    END IF;

    IF length(v_email) > 254
       OR v_email !~
          '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    THEN

        RETURN QUERY
        SELECT FALSE, 'INVALID_EMAIL'::TEXT,
               '{"message":"Invalid email"}'::JSONB;

        RETURN;
    END IF;

    RETURN QUERY
    SELECT TRUE, NULL::TEXT,
           jsonb_build_object(
               'name', trim(v_name),
               'email', lower(trim(v_email)),
               'quantity', v_quantity
           );
END;
$$;


-- ============================================================
-- ENDPOINT AUTHORIZATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION credential_can_access_endpoint(
    p_credential_id BIGINT,
    p_endpoint_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT
        is_credential_eligible(p_credential_id)
        AND EXISTS (
            SELECT 1
            FROM api_endpoints e
            LEFT JOIN credential_scopes cs
                ON cs.credential_id = p_credential_id
            WHERE e.endpoint_id = p_endpoint_id
              AND e.is_active = TRUE
              AND (
                  e.required_scope_id IS NULL OR
                  cs.scope_id = e.required_scope_id
              )
        );
$$;


-- ============================================================
-- REQUEST PROCESSING PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE process_api_request(
    p_credential_id BIGINT,
    p_endpoint_id BIGINT,
    p_source_ip INET,
    p_payload JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_consumer_id BIGINT;
    v_policy_id BIGINT;
    v_limit INTEGER;
    v_window INTEGER;
    v_request_count BIGINT;
    v_validation_id BIGINT;
    v_valid BOOLEAN;
    v_error_code TEXT;
    v_details JSONB;
    v_decision security_decision;
    v_status SMALLINT;
BEGIN

    SELECT consumer_id
    INTO v_consumer_id
    FROM api_credentials
    WHERE credential_id = p_credential_id;

    IF NOT FOUND OR NOT is_credential_eligible(p_credential_id) THEN

        v_decision := 'AUTHENTICATION_FAILED';
        v_status := 401;

    ELSIF NOT credential_can_access_endpoint(
        p_credential_id,
        p_endpoint_id
    ) THEN

        v_decision := 'AUTHORIZATION_FAILED';
        v_status := 403;

    ELSE

        SELECT
            rl.policy_id,
            rl.requests_allowed,
            rl.window_seconds
        INTO
            v_policy_id,
            v_limit,
            v_window
        FROM endpoint_rate_limits er
        JOIN rate_limit_policies rl
          ON rl.policy_id = er.policy_id
        WHERE er.endpoint_id = p_endpoint_id
          AND rl.is_active = TRUE;

        IF FOUND THEN

            SELECT COUNT(*)
            INTO v_request_count
            FROM api_requests r
            WHERE r.credential_id = p_credential_id
              AND r.endpoint_id = p_endpoint_id
              AND r.created_at >=
                  NOW() - make_interval(secs => v_window)
              AND r.decision IN (
                  'ALLOWED',
                  'VALIDATION_FAILED'
              );

        ELSE
            v_limit := 2147483647;
            v_request_count := 0;
        END IF;

        IF v_request_count >= v_limit THEN

            v_decision := 'RATE_LIMITED';
            v_status := 429;

        ELSE

            SELECT valid, error_code, details
            INTO v_valid, v_error_code, v_details
            FROM validate_order_payload(p_payload);

            INSERT INTO validation_results (
                is_valid,
                validation_rule,
                error_code,
                details
            )
            VALUES (
                v_valid,
                'ORDER_SCHEMA',
                v_error_code,
                v_details
            )
            RETURNING validation_id INTO v_validation_id;

            IF NOT v_valid THEN

                v_decision := 'VALIDATION_FAILED';
                v_status := 400;

            ELSE

                v_decision := 'ALLOWED';
                v_status := 201;

                UPDATE api_credentials
                SET last_used_at = NOW()
                WHERE credential_id = p_credential_id;

            END IF;
        END IF;
    END IF;

    INSERT INTO api_requests (
        credential_id,
        endpoint_id,
        validation_id,
        source_ip,
        decision,
        http_status
    )
    VALUES (
        p_credential_id,
        p_endpoint_id,
        v_validation_id,
        p_source_ip,
        v_decision,
        v_status
    );

    INSERT INTO security_audit (
        credential_id,
        consumer_id,
        event_type,
        decision,
        source_ip,
        event_details
    )
    VALUES (
        p_credential_id,
        v_consumer_id,
        'API_REQUEST',
        v_decision,
        p_source_ip,
        jsonb_build_object(
            'endpoint_id', p_endpoint_id,
            'http_status', v_status
        )
    );

END;
$$;


-- ============================================================
-- AUTOMATIC AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION audit_credential_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF NEW.status IS DISTINCT FROM OLD.status THEN

        INSERT INTO security_audit (
            credential_id,
            event_type,
            decision,
            event_details
        )
        VALUES (
            NEW.credential_id,
            'CREDENTIAL_STATUS_CHANGED',
            'BLOCKED',
            jsonb_build_object(
                'old_status', OLD.status,
                'new_status', NEW.status
            )
        );

    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_credential_status_audit
AFTER UPDATE OF status
ON api_credentials
FOR EACH ROW
WHEN (OLD.status IS DISTINCT FROM NEW.status)
EXECUTE FUNCTION audit_credential_changes();


-- ============================================================
-- REPORTING VIEW
-- ============================================================

CREATE OR REPLACE VIEW consumer_security_report AS
SELECT
    u.consumer_id,
    u.consumer_name,
    COUNT(DISTINCT c.credential_id) AS total_credentials,

    COUNT(DISTINCT c.credential_id)
        FILTER (WHERE c.status = 'ACTIVE')
        AS active_credentials,

    COUNT(r.request_id) AS total_requests,

    COUNT(r.request_id)
        FILTER (WHERE r.decision = 'ALLOWED')
        AS successful_requests,

    COUNT(r.request_id)
        FILTER (WHERE r.decision = 'AUTHENTICATION_FAILED')
        AS authentication_failures,

    COUNT(r.request_id)
        FILTER (WHERE r.decision = 'AUTHORIZATION_FAILED')
        AS authorization_failures,

    COUNT(r.request_id)
        FILTER (WHERE r.decision = 'RATE_LIMITED')
        AS rate_limited_requests,

    COUNT(r.request_id)
        FILTER (WHERE r.decision = 'VALIDATION_FAILED')
        AS validation_failures

FROM api_consumers u

LEFT JOIN api_credentials c
    ON c.consumer_id = u.consumer_id

LEFT JOIN api_requests r
    ON r.credential_id = c.credential_id

GROUP BY
    u.consumer_id,
    u.consumer_name;


-- ============================================================
-- SAMPLE DATA
-- ============================================================

INSERT INTO api_consumers (
    consumer_name,
    contact_email
)
VALUES
    ('Payment Service', 'payments@example.com'),
    ('Inventory Service', 'inventory@example.com'),
    ('Reporting Service', 'reports@example.com');


INSERT INTO api_scopes (
    scope_name,
    description
)
VALUES
    ('orders:create', 'Create new orders'),
    ('orders:read', 'Read order records'),
    ('orders:update', 'Modify existing orders'),
    ('reports:read', 'Read analytical reports');


INSERT INTO api_credentials (
    consumer_id,
    key_fingerprint,
    key_prefix,
    status,
    expires_at
)
VALUES
    (
        1,
        'sha256_demo_payment_fingerprint',
        'ak_payment',
        'ACTIVE',
        NOW() + INTERVAL '30 days'
    ),
    (
        2,
        'sha256_demo_inventory_fingerprint',
        'ak_inventory',
        'ACTIVE',
        NOW() + INTERVAL '30 days'
    ),
    (
        3,
        'sha256_demo_reporting_fingerprint',
        'ak_reporting',
        'ACTIVE',
        NOW() + INTERVAL '30 days'
    );


INSERT INTO credential_scopes (
    credential_id,
    scope_id
)
VALUES
    (1, 1),
    (1, 2),
    (2, 1),
    (2, 3),
    (3, 4);


INSERT INTO api_endpoints (
    endpoint_path,
    method,
    required_scope_id
)
VALUES
    ('/api/v1/orders', 'POST', 1),
    ('/api/v1/orders', 'GET', 2),
    ('/api/v1/reports', 'GET', 4);


INSERT INTO rate_limit_policies (
    policy_name,
    requests_allowed,
    window_seconds,
    burst_capacity
)
VALUES
    ('STANDARD', 100, 60, 20),
    ('RESTRICTED', 20, 60, 5),
    ('HIGH_VOLUME', 1000, 60, 100);


INSERT INTO endpoint_rate_limits (
    endpoint_id,
    policy_id
)
VALUES
    (1, 1),
    (2, 2),
    (3, 3);


-- ============================================================
-- SAMPLE VALIDATION RESULTS
-- ============================================================

INSERT INTO validation_results (
    is_valid,
    validation_rule,
    details
)
VALUES
    (
        TRUE,
        'ORDER_SCHEMA',
        '{"name":"Example User","quantity":5}'::JSONB
    ),
    (
        FALSE,
        'ORDER_SCHEMA',
        '{"error":"Invalid quantity","received":-5}'::JSONB
    );


-- ============================================================
-- SAMPLE REQUEST RECORDS
-- ============================================================

INSERT INTO api_requests (
    credential_id,
    endpoint_id,
    validation_id,
    source_ip,
    decision,
    http_status,
    response_time_ms,
    request_size_bytes
)
VALUES
    (
        1, 1, 1, '192.0.2.10',
        'ALLOWED', 201, 45, 256
    ),
    (
        1, 1, 2, '192.0.2.10',
        'VALIDATION_FAILED', 400, 12, 128
    ),
    (
        2, 1, NULL, '192.0.2.20',
        'RATE_LIMITED', 429, 3, 128
    ),
    (
        3, 1, NULL, '192.0.2.30',
        'AUTHORIZATION_FAILED', 403, 8, 128
    );


-- ============================================================
-- SAMPLE SECURITY EVENTS
-- ============================================================

INSERT INTO security_audit (
    credential_id,
    consumer_id,
    event_type,
    decision,
    source_ip,
    event_details
)
VALUES
    (
        1, 1, 'API_REQUEST',
        'ALLOWED', '192.0.2.10',
        '{"endpoint":"/api/v1/orders"}'
    ),
    (
        1, 1, 'INVALID_PAYLOAD',
        'VALIDATION_FAILED', '192.0.2.10',
        '{"field":"quantity"}'
    ),
    (
        2, 2, 'RATE_LIMIT',
        'RATE_LIMITED', '192.0.2.20',
        '{"policy":"STANDARD"}'
    ),
    (
        3, 3, 'SCOPE_VIOLATION',
        'AUTHORIZATION_FAILED', '192.0.2.30',
        '{"required_scope":"orders:create"}'
    );


-- ============================================================
-- QUERY 1: ACTIVE API CREDENTIALS
-- ============================================================

SELECT
    c.credential_id,
    u.consumer_name,
    c.key_prefix,
    c.status,
    c.expires_at,
    is_credential_eligible(c.credential_id) AS eligible
FROM api_credentials c
JOIN api_consumers u
    ON u.consumer_id = c.consumer_id
ORDER BY c.credential_id;


-- ============================================================
-- QUERY 2: EXPIRED CREDENTIAL DETECTION
-- ============================================================

SELECT
    credential_id,
    consumer_id,
    expires_at
FROM api_credentials
WHERE status = 'ACTIVE'
  AND expires_at <= NOW();


-- ============================================================
-- QUERY 3: SCOPE-BASED AUTHORIZATION
-- ============================================================

SELECT
    u.consumer_name,
    e.endpoint_path,
    e.method,
    s.scope_name,
    credential_can_access_endpoint(
        c.credential_id,
        e.endpoint_id
    ) AS authorized
FROM api_credentials c
JOIN api_consumers u
    ON u.consumer_id = c.consumer_id
CROSS JOIN api_endpoints e
LEFT JOIN api_scopes s
    ON s.scope_id = e.required_scope_id
ORDER BY
    u.consumer_name,
    e.endpoint_path;


-- ============================================================
-- QUERY 4: REQUEST AGGREGATION
-- ============================================================

SELECT
    decision,
    COUNT(*) AS request_count,
    ROUND(
        AVG(response_time_ms),
        2
    ) AS average_response_ms
FROM api_requests
GROUP BY decision
ORDER BY request_count DESC;


-- ============================================================
-- QUERY 5: SECURITY FAILURE RATE
-- ============================================================

SELECT
    COUNT(*) AS total_requests,

    COUNT(*) FILTER (
        WHERE decision <> 'ALLOWED'
    ) AS failed_requests,

    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE decision <> 'ALLOWED'
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS failure_percentage

FROM api_requests;


-- ============================================================
-- QUERY 6: TOP RATE-LIMITED CONSUMERS
-- ============================================================

SELECT
    u.consumer_name,
    COUNT(*) AS blocked_requests
FROM api_requests r
JOIN api_credentials c
    ON c.credential_id = r.credential_id
JOIN api_consumers u
    ON u.consumer_id = c.consumer_id
WHERE r.decision = 'RATE_LIMITED'
GROUP BY u.consumer_name
ORDER BY blocked_requests DESC;


-- ============================================================
-- QUERY 7: RECENT SECURITY AUDIT
-- ============================================================

SELECT
    audit_id,
    event_type,
    decision,
    source_ip,
    occurred_at,
    event_details
FROM security_audit
ORDER BY occurred_at DESC
LIMIT 50;


-- ============================================================
-- QUERY 8: CONSUMER SECURITY REPORT
-- ============================================================

SELECT *
FROM consumer_security_report
ORDER BY total_requests DESC;


-- ============================================================
-- QUERY 9: VALIDATION FAILURE ANALYSIS
-- ============================================================

SELECT
    validation_rule,
    error_code,
    COUNT(*) AS failure_count
FROM validation_results
WHERE is_valid = FALSE
GROUP BY
    validation_rule,
    error_code
ORDER BY failure_count DESC;


-- ============================================================
-- QUERY 10: EXPIRED CREDENTIAL PROCESSING
-- ============================================================

SELECT expire_api_credentials() AS expired_credentials;


-- ============================================================
-- TRANSACTION: SAFE CREDENTIAL REVOCATION
-- ============================================================

SAVEPOINT before_revocation;

SELECT revoke_api_credential(2);

-- Review the change before committing.
SELECT
    credential_id,
    status,
    revoked_at
FROM api_credentials
WHERE credential_id = 2;

-- Keep the revocation.
RELEASE SAVEPOINT before_revocation;


-- ============================================================
-- ELIGIBILITY EVALUATION
-- ============================================================

WITH credential_evaluation AS (
    SELECT
        c.credential_id,
        u.consumer_name,
        c.status,
        c.expires_at,
        is_credential_eligible(c.credential_id)
            AS credential_eligible
    FROM api_credentials c
    JOIN api_consumers u
        ON u.consumer_id = c.consumer_id
)
SELECT
    *,
    CASE
        WHEN credential_eligible
            THEN 'ELIGIBLE'
        ELSE 'BLOCKED'
    END AS access_state
FROM credential_evaluation
ORDER BY credential_id;


COMMIT;
