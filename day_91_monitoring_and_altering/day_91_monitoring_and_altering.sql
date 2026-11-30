-- ============================================================
-- MONITORING AND ALERTING DATABASE
-- PostgreSQL 15+
--
-- Domain:
-- Metrics -> Threshold Rules -> Alert Evaluations -> Alerts
-- -> Incidents -> Incident Events -> Dashboards
--
-- Execute as a database role with schema creation privileges.
-- ============================================================

BEGIN;

DROP SCHEMA IF EXISTS monitoring CASCADE;
CREATE SCHEMA monitoring;

SET search_path TO monitoring, public;

-- ------------------------------------------------------------
-- 1. ENUMERATED DOMAIN STATES
-- ------------------------------------------------------------

CREATE TYPE severity_level AS ENUM (
    'INFO',
    'WARNING',
    'CRITICAL'
);

CREATE TYPE alert_status AS ENUM (
    'FIRING',
    'RESOLVED'
);

CREATE TYPE incident_status AS ENUM (
    'OPEN',
    'ACKNOWLEDGED',
    'INVESTIGATING',
    'RESOLVED'
);

CREATE TYPE comparison_operator AS ENUM (
    'GT',
    'GTE',
    'LT',
    'LTE',
    'EQ'
);

-- ------------------------------------------------------------
-- 2. CORE ENTITIES
-- ------------------------------------------------------------

CREATE TABLE monitoring_sources (
    source_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_name VARCHAR(150) NOT NULL UNIQUE,
    environment VARCHAR(30) NOT NULL,
    hostname VARCHAR(255) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_environment CHECK (
        environment IN ('development', 'testing', 'staging', 'production')
    )
);

CREATE TABLE metric_definitions (
    metric_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    metric_name VARCHAR(120) NOT NULL UNIQUE,
    unit VARCHAR(30) NOT NULL,
    description TEXT,
    metric_type VARCHAR(20) NOT NULL DEFAULT 'GAUGE',
    active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT valid_metric_type CHECK (
        metric_type IN ('GAUGE', 'COUNTER')
    )
);

CREATE TABLE monitoring_metrics (
    observation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    metric_id BIGINT NOT NULL REFERENCES metric_definitions(metric_id),
    source_id BIGINT NOT NULL REFERENCES monitoring_sources(source_id),
    metric_value DOUBLE PRECISION NOT NULL,
    observed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    tags JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT finite_metric_value CHECK (
        metric_value NOT IN (
            'Infinity'::DOUBLE PRECISION,
            '-Infinity'::DOUBLE PRECISION,
            'NaN'::DOUBLE PRECISION
        )
    ),

    CONSTRAINT valid_tags CHECK (
        jsonb_typeof(tags) = 'object'
    )
);

CREATE TABLE monitoring_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(100) NOT NULL UNIQUE,
    email VARCHAR(255) NOT NULL UNIQUE,
    role VARCHAR(30) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT valid_user_role CHECK (
        role IN ('VIEWER', 'OPERATOR', 'ENGINEER', 'ADMIN')
    )
);

-- ------------------------------------------------------------
-- 3. THRESHOLD POLICIES
-- ------------------------------------------------------------

CREATE TABLE alert_rules (
    rule_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rule_name VARCHAR(150) NOT NULL UNIQUE,
    metric_id BIGINT NOT NULL REFERENCES metric_definitions(metric_id),
    comparison comparison_operator NOT NULL,
    threshold DOUBLE PRECISION NOT NULL,
    severity severity_level NOT NULL,
    required_samples INTEGER NOT NULL DEFAULT 1,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    description TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT positive_required_samples CHECK (
        required_samples > 0
    ),

    CONSTRAINT finite_threshold CHECK (
        threshold NOT IN (
            'Infinity'::DOUBLE PRECISION,
            '-Infinity'::DOUBLE PRECISION,
            'NaN'::DOUBLE PRECISION
        )
    )
);

-- ------------------------------------------------------------
-- 4. ALERT AND INCIDENT MANAGEMENT
-- ------------------------------------------------------------

CREATE TABLE alerts (
    alert_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    rule_id BIGINT NOT NULL REFERENCES alert_rules(rule_id),
    metric_id BIGINT NOT NULL REFERENCES metric_definitions(metric_id),
    source_id BIGINT NOT NULL REFERENCES monitoring_sources(source_id),
    incident_id BIGINT,
    status alert_status NOT NULL DEFAULT 'FIRING',
    current_value DOUBLE PRECISION NOT NULL,
    threshold_value DOUBLE PRECISION NOT NULL,
    severity severity_level NOT NULL,
    first_triggered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ,

    CONSTRAINT valid_alert_resolution CHECK (
        (status = 'FIRING' AND resolved_at IS NULL)
        OR
        (status = 'RESOLVED' AND resolved_at IS NOT NULL)
    )
);

CREATE UNIQUE INDEX one_active_alert_per_rule_source
ON alerts(rule_id, source_id)
WHERE status = 'FIRING';

CREATE TABLE incidents (
    incident_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    incident_title VARCHAR(255) NOT NULL,
    severity severity_level NOT NULL,
    status incident_status NOT NULL DEFAULT 'OPEN',
    assigned_to BIGINT REFERENCES monitoring_users(user_id),
    description TEXT,
    resolution TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    acknowledged_at TIMESTAMPTZ,
    resolved_at TIMESTAMPTZ,

    CONSTRAINT valid_incident_resolution CHECK (
        (status = 'RESOLVED' AND resolved_at IS NOT NULL)
        OR
        (status <> 'RESOLVED' AND resolved_at IS NULL)
    )
);

ALTER TABLE alerts
ADD CONSTRAINT alerts_incident_fk
FOREIGN KEY (incident_id)
REFERENCES incidents(incident_id);

CREATE TABLE incident_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    incident_id BIGINT NOT NULL REFERENCES incidents(incident_id),
    actor_id BIGINT REFERENCES monitoring_users(user_id),
    event_type VARCHAR(40) NOT NULL,
    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_event_type CHECK (
        event_type IN (
            'CREATED',
            'ACKNOWLEDGED',
            'INVESTIGATION_STARTED',
            'ALERT_ATTACHED',
            'ALERT_RECOVERED',
            'RESOLVED',
            'REOPENED'
        )
    )
);

-- ------------------------------------------------------------
-- 5. AUTOMATED STATUS CHECKS
-- ------------------------------------------------------------

CREATE TABLE status_checks (
    check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source_id BIGINT NOT NULL REFERENCES monitoring_sources(source_id),
    check_name VARCHAR(120) NOT NULL,
    status VARCHAR(20) NOT NULL,
    response_time_ms NUMERIC(12, 3),
    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    details JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT valid_check_status CHECK (
        status IN ('PASS', 'FAIL', 'DEGRADED', 'UNKNOWN')
    ),

    CONSTRAINT valid_response_time CHECK (
        response_time_ms IS NULL OR response_time_ms >= 0
    )
);

-- ------------------------------------------------------------
-- 6. DASHBOARD CONFIGURATION
-- ------------------------------------------------------------

CREATE TABLE dashboards (
    dashboard_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    dashboard_name VARCHAR(150) NOT NULL UNIQUE,
    owner_id BIGINT REFERENCES monitoring_users(user_id),
    description TEXT,
    refresh_seconds INTEGER NOT NULL DEFAULT 30,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_refresh CHECK (refresh_seconds >= 5)
);

CREATE TABLE dashboard_widgets (
    widget_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    dashboard_id BIGINT NOT NULL
        REFERENCES dashboards(dashboard_id) ON DELETE CASCADE,
    widget_title VARCHAR(150) NOT NULL,
    widget_type VARCHAR(30) NOT NULL,
    metric_id BIGINT REFERENCES metric_definitions(metric_id),
    configuration JSONB NOT NULL DEFAULT '{}'::JSONB,
    display_order INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT valid_widget_type CHECK (
        widget_type IN (
            'LINE_CHART',
            'BAR_CHART',
            'GAUGE',
            'STAT_CARD',
            'ALERT_TABLE',
            'INCIDENT_TABLE'
        )
    )
);

-- ------------------------------------------------------------
-- 7. INDEXES FOR TIME-SERIES AND OPERATIONAL QUERIES
-- ------------------------------------------------------------

CREATE INDEX metric_time_lookup
ON monitoring_metrics(metric_id, observed_at DESC);

CREATE INDEX source_metric_time_lookup
ON monitoring_metrics(source_id, metric_id, observed_at DESC);

CREATE INDEX metric_tags_lookup
ON monitoring_metrics USING GIN(tags);

CREATE INDEX active_alert_lookup
ON alerts(status, severity, last_updated_at DESC);

CREATE INDEX incident_queue_lookup
ON incidents(status, severity, created_at DESC);

CREATE INDEX incident_assignment_lookup
ON incidents(assigned_to, status);

CREATE INDEX incident_events_timeline
ON incident_events(incident_id, created_at DESC);

CREATE INDEX status_check_history
ON status_checks(source_id, check_name, checked_at DESC);

-- ------------------------------------------------------------
-- 8. RULE EVALUATION FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_threshold(
    p_value DOUBLE PRECISION,
    p_threshold DOUBLE PRECISION,
    p_operator comparison_operator
)
RETURNS BOOLEAN
LANGUAGE SQL
IMMUTABLE
STRICT
AS $$
    SELECT CASE p_operator
        WHEN 'GT' THEN p_value > p_threshold
        WHEN 'GTE' THEN p_value >= p_threshold
        WHEN 'LT' THEN p_value < p_threshold
        WHEN 'LTE' THEN p_value <= p_threshold
        WHEN 'EQ' THEN p_value = p_threshold
    END;
$$;

-- ------------------------------------------------------------
-- 9. AUTOMATIC INCIDENT AUDIT TRIGGER
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION audit_incident_state()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_event_type VARCHAR(40);
BEGIN
    NEW.updated_at := NOW();

    IF TG_OP = 'INSERT' THEN
        v_event_type := 'CREATED';

    ELSIF OLD.status IS DISTINCT FROM NEW.status THEN
        v_event_type := CASE NEW.status
            WHEN 'ACKNOWLEDGED' THEN 'ACKNOWLEDGED'
            WHEN 'INVESTIGATING' THEN 'INVESTIGATION_STARTED'
            WHEN 'RESOLVED' THEN 'RESOLVED'
            WHEN 'OPEN' THEN 'REOPENED'
        END;
    ELSE
        RETURN NEW;
    END IF;

    IF NEW.status = 'ACKNOWLEDGED' THEN
        NEW.acknowledged_at := COALESCE(
            NEW.acknowledged_at,
            NOW()
        );
    END IF;

    IF NEW.status = 'RESOLVED' THEN
        NEW.resolved_at := COALESCE(
            NEW.resolved_at,
            NOW()
        );
    ELSE
        NEW.resolved_at := NULL;
    END IF;

    INSERT INTO incident_events (
        incident_id,
        event_type,
        event_details
    )
    VALUES (
        NEW.incident_id,
        v_event_type,
        jsonb_build_object(
            'previous_status',
            CASE WHEN TG_OP = 'UPDATE'
                THEN OLD.status::TEXT
                ELSE NULL
            END,
            'new_status',
            NEW.status::TEXT
        )
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER incident_state_audit
BEFORE INSERT OR UPDATE OF status
ON incidents
FOR EACH ROW
EXECUTE FUNCTION audit_incident_state();

-- ------------------------------------------------------------
-- 10. METRIC INGESTION PROCEDURE
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE ingest_metric(
    p_metric_name VARCHAR,
    p_source_name VARCHAR,
    p_value DOUBLE PRECISION,
    p_tags JSONB DEFAULT '{}'::JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_metric_id BIGINT;
    v_source_id BIGINT;
BEGIN
    IF p_value IN (
        'Infinity'::DOUBLE PRECISION,
        '-Infinity'::DOUBLE PRECISION,
        'NaN'::DOUBLE PRECISION
    ) THEN
        RAISE EXCEPTION 'Metric value must be finite';
    END IF;

    SELECT metric_id
    INTO v_metric_id
    FROM metric_definitions
    WHERE metric_name = p_metric_name
      AND active = TRUE;

    IF v_metric_id IS NULL THEN
        RAISE EXCEPTION 'Unknown or inactive metric: %',
            p_metric_name;
    END IF;

    SELECT source_id
    INTO v_source_id
    FROM monitoring_sources
    WHERE source_name = p_source_name
      AND active = TRUE;

    IF v_source_id IS NULL THEN
        RAISE EXCEPTION 'Unknown or inactive source: %',
            p_source_name;
    END IF;

    INSERT INTO monitoring_metrics (
        metric_id,
        source_id,
        metric_value,
        tags
    )
    VALUES (
        v_metric_id,
        v_source_id,
        p_value,
        COALESCE(p_tags, '{}'::JSONB)
    );
END;
$$;

-- ------------------------------------------------------------
-- 11. ALERT EVALUATION PROCEDURE
-- Evaluates sustained violations using the latest N samples.
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE evaluate_alert_rules()
LANGUAGE plpgsql
AS $$
DECLARE
    v_rule RECORD;
    v_metric RECORD;
    v_incident_id BIGINT;
    v_alert_id BIGINT;
    v_triggered BOOLEAN;
BEGIN
    FOR v_rule IN
        SELECT *
        FROM alert_rules
        WHERE enabled = TRUE
    LOOP
        FOR v_metric IN
            SELECT DISTINCT source_id
            FROM monitoring_metrics
            WHERE metric_id = v_rule.metric_id
        LOOP
            SELECT
                COUNT(*) = v_rule.required_samples
                AND BOOL_AND(
                    evaluate_threshold(
                        sample.metric_value,
                        v_rule.threshold,
                        v_rule.comparison
                    )
                )
            INTO v_triggered
            FROM (
                SELECT metric_value
                FROM monitoring_metrics
                WHERE metric_id = v_rule.metric_id
                  AND source_id = v_metric.source_id
                ORDER BY observed_at DESC, observation_id DESC
                LIMIT v_rule.required_samples
            ) AS sample;

            IF COALESCE(v_triggered, FALSE) THEN

                -- Reuse an existing active alert for the same rule/source.
                SELECT alert_id
                INTO v_alert_id
                FROM alerts
                WHERE rule_id = v_rule.rule_id
                  AND source_id = v_metric.source_id
                  AND status = 'FIRING'
                FOR UPDATE;

                IF v_alert_id IS NOT NULL THEN
                    UPDATE alerts
                    SET current_value = (
                        SELECT metric_value
                        FROM monitoring_metrics
                        WHERE metric_id = v_rule.metric_id
                          AND source_id = v_metric.source_id
                        ORDER BY observed_at DESC, observation_id DESC
                        LIMIT 1
                    ),
                    last_updated_at = NOW()
                    WHERE alert_id = v_alert_id;

                    CONTINUE;
                END IF;

                SELECT incident_id
                INTO v_incident_id
                FROM incidents
                WHERE severity = v_rule.severity
                  AND status <> 'RESOLVED'
                ORDER BY created_at
                LIMIT 1
                FOR UPDATE;

                IF v_incident_id IS NULL THEN
                    INSERT INTO incidents (
                        incident_title,
                        severity,
                        description
                    )
                    VALUES (
                        v_rule.rule_name,
                        v_rule.severity,
                        v_rule.description
                    )
                    RETURNING incident_id
                    INTO v_incident_id;
                END IF;

                INSERT INTO alerts (
                    rule_id,
                    metric_id,
                    source_id,
                    incident_id,
                    current_value,
                    threshold_value,
                    severity
                )
                SELECT
                    v_rule.rule_id,
                    v_rule.metric_id,
                    v_metric.source_id,
                    v_incident_id,
                    latest.metric_value,
                    v_rule.threshold,
                    v_rule.severity
                FROM monitoring_metrics latest
                WHERE latest.metric_id = v_rule.metric_id
                  AND latest.source_id = v_metric.source_id
                ORDER BY latest.observed_at DESC,
                         latest.observation_id DESC
                LIMIT 1
                ON CONFLICT DO NOTHING
                RETURNING alert_id INTO v_alert_id;

                IF v_alert_id IS NOT NULL THEN
                    INSERT INTO incident_events (
                        incident_id,
                        event_type,
                        event_details
                    )
                    VALUES (
                        v_incident_id,
                        'ALERT_ATTACHED',
                        jsonb_build_object(
                            'alert_id', v_alert_id,
                            'rule_id', v_rule.rule_id
                        )
                    );
                END IF;
            ELSE
                -- Recover alerts after threshold conditions clear.
                UPDATE alerts
                SET status = 'RESOLVED',
                    resolved_at = NOW(),
                    last_updated_at = NOW()
                WHERE rule_id = v_rule.rule_id
                  AND source_id = v_metric.source_id
                  AND status = 'FIRING';

                -- Resolve incidents only when no firing alerts remain.
                UPDATE incidents i
                SET status = 'RESOLVED',
                    resolution = 'All associated alerts recovered',
                    resolved_at = NOW()
                WHERE i.incident_id IN (
                    SELECT DISTINCT a.incident_id
                    FROM alerts a
                    WHERE a.rule_id = v_rule.rule_id
                      AND a.source_id = v_metric.source_id
                      AND a.status = 'RESOLVED'
                      AND a.incident_id IS NOT NULL
                )
                AND i.status <> 'RESOLVED'
                AND NOT EXISTS (
                    SELECT 1
                    FROM alerts active
                    WHERE active.incident_id = i.incident_id
                      AND active.status = 'FIRING'
                );
            END IF;
        END LOOP;
    END LOOP;
END;
$$;

-- ------------------------------------------------------------
-- 12. REPORTING VIEWS
-- ------------------------------------------------------------

CREATE VIEW latest_metric_dashboard AS
SELECT DISTINCT ON (m.metric_id, m.source_id)
    md.metric_name,
    md.unit,
    s.source_name,
    s.environment,
    m.metric_value,
    m.observed_at
FROM monitoring_metrics m
JOIN metric_definitions md
    ON md.metric_id = m.metric_id
JOIN monitoring_sources s
    ON s.source_id = m.source_id
ORDER BY
    m.metric_id,
    m.source_id,
    m.observed_at DESC,
    m.observation_id DESC;

CREATE VIEW active_alert_dashboard AS
SELECT
    a.alert_id,
    r.rule_name,
    md.metric_name,
    s.source_name,
    a.current_value,
    a.threshold_value,
    a.severity,
    a.first_triggered_at,
    i.incident_id,
    i.status AS incident_status
FROM alerts a
JOIN alert_rules r ON r.rule_id = a.rule_id
JOIN metric_definitions md ON md.metric_id = a.metric_id
JOIN monitoring_sources s ON s.source_id = a.source_id
LEFT JOIN incidents i ON i.incident_id = a.incident_id
WHERE a.status = 'FIRING';

CREATE VIEW incident_dashboard AS
SELECT
    i.incident_id,
    i.incident_title,
    i.severity,
    i.status,
    u.username AS assigned_to,
    COUNT(a.alert_id) AS total_alerts,
    COUNT(a.alert_id) FILTER (
        WHERE a.status = 'FIRING'
    ) AS active_alerts,
    i.created_at,
    i.updated_at
FROM incidents i
LEFT JOIN monitoring_users u ON u.user_id = i.assigned_to
LEFT JOIN alerts a ON a.incident_id = i.incident_id
GROUP BY i.incident_id, u.username;

-- ------------------------------------------------------------
-- 13. SAMPLE DATA
-- ------------------------------------------------------------

INSERT INTO monitoring_sources (
    source_name,
    environment,
    hostname
)
VALUES
    ('application-server-01', 'production', 'app-01.internal'),
    ('application-server-02', 'production', 'app-02.internal'),
    ('api-gateway-01', 'production', 'gateway-01.internal'),
    ('test-server-01', 'testing', 'test-01.internal');

INSERT INTO metric_definitions (
    metric_name,
    unit,
    description
)
VALUES
    ('cpu_usage', '%', 'CPU utilization percentage'),
    ('memory_usage', '%', 'Memory utilization percentage'),
    ('api_latency', 'ms', 'API response latency'),
    ('request_rate', 'requests/s', 'Incoming request rate'),
    ('error_rate', '%', 'Application error percentage');

INSERT INTO monitoring_users (
    username,
    email,
    role
)
VALUES
    ('admin_operator', 'admin@example.com', 'ADMIN'),
    ('operations_engineer', 'ops@example.com', 'ENGINEER'),
    ('monitoring_viewer', 'viewer@example.com', 'VIEWER');

INSERT INTO alert_rules (
    rule_name,
    metric_id,
    comparison,
    threshold,
    severity,
    required_samples,
    description
)
SELECT
    rule_data.rule_name,
    md.metric_id,
    rule_data.comparison::comparison_operator,
    rule_data.threshold,
    rule_data.severity::severity_level,
    rule_data.required_samples,
    rule_data.description
FROM (
    VALUES
        (
            'High CPU Utilization',
            'cpu_usage',
            'GT',
            85.0,
            'CRITICAL',
            2,
            'CPU usage remains above 85 percent'
        ),
        (
            'High Memory Utilization',
            'memory_usage',
            'GT',
            90.0,
            'WARNING',
            2,
            'Memory usage remains above 90 percent'
        ),
        (
            'High API Latency',
            'api_latency',
            'GT',
            500.0,
            'CRITICAL',
            2,
            'API latency remains above 500 milliseconds'
        ),
        (
            'High Error Rate',
            'error_rate',
            'GT',
            5.0,
            'CRITICAL',
            3,
            'Application error rate remains above five percent'
        )
) AS rule_data(
    rule_name,
    metric_name,
    comparison,
    threshold,
    severity,
    required_samples,
    description
)
JOIN metric_definitions md
    ON md.metric_name = rule_data.metric_name;

INSERT INTO dashboards (
    dashboard_name,
    owner_id,
    description,
    refresh_seconds
)
SELECT
    'Production Operations Dashboard',
    user_id,
    'Production infrastructure and application health',
    30
FROM monitoring_users
WHERE username = 'admin_operator';

INSERT INTO dashboard_widgets (
    dashboard_id,
    widget_title,
    widget_type,
    metric_id,
    display_order
)
SELECT
    d.dashboard_id,
    widget.widget_title,
    widget.widget_type,
    md.metric_id,
    widget.display_order
FROM dashboards d
CROSS JOIN (
    VALUES
        ('CPU Utilization', 'LINE_CHART', 'cpu_usage', 1),
        ('Memory Utilization', 'GAUGE', 'memory_usage', 2),
        ('API Latency', 'LINE_CHART', 'api_latency', 3),
        ('Active Alerts', 'ALERT_TABLE', NULL, 4),
        ('Open Incidents', 'INCIDENT_TABLE', NULL, 5)
) AS widget(
    widget_title,
    widget_type,
    metric_name,
    display_order
)
LEFT JOIN metric_definitions md
    ON md.metric_name = widget.metric_name
WHERE d.dashboard_name = 'Production Operations Dashboard';

-- ------------------------------------------------------------
-- 14. INGESTION EXAMPLES
-- ------------------------------------------------------------

CALL ingest_metric(
    'cpu_usage',
    'application-server-01',
    40,
    '{"region":"north","service":"application"}'
);

CALL ingest_metric(
    'memory_usage',
    'application-server-01',
    50,
    '{"region":"north"}'
);

CALL ingest_metric(
    'api_latency',
    'api-gateway-01',
    100,
    '{"endpoint":"/api/orders"}'
);

CALL ingest_metric(
    'cpu_usage',
    'application-server-01',
    91,
    '{"region":"north"}'
);

CALL ingest_metric(
    'cpu_usage',
    'application-server-01',
    94,
    '{"region":"north"}'
);

CALL ingest_metric(
    'memory_usage',
    'application-server-01',
    95,
    '{"region":"north"}'
);

CALL ingest_metric(
    'memory_usage',
    'application-server-01',
    96,
    '{"region":"north"}'
);

CALL ingest_metric(
    'api_latency',
    'api-gateway-01',
    650,
    '{"endpoint":"/api/orders"}'
);

CALL ingest_metric(
    'api_latency',
    'api-gateway-01',
    700,
    '{"endpoint":"/api/orders"}'
);

CALL ingest_metric(
    'error_rate',
    'application-server-02',
    8,
    '{"service":"payment"}'
);

CALL ingest_metric(
    'error_rate',
    'application-server-02',
    9,
    '{"service":"payment"}'
);

CALL ingest_metric(
    'error_rate',
    'application-server-02',
    10,
    '{"service":"payment"}'
);

-- ------------------------------------------------------------
-- 15. EXECUTE THRESHOLD EVALUATION
-- ------------------------------------------------------------

CALL evaluate_alert_rules();

-- ------------------------------------------------------------
-- 16. STATUS CHECK DATA
-- ------------------------------------------------------------

INSERT INTO status_checks (
    source_id,
    check_name,
    status,
    response_time_ms,
    details
)
SELECT
    source_id,
    'HTTP Health Check',
    CASE
        WHEN source_name = 'application-server-02'
        THEN 'FAIL'
        ELSE 'PASS'
    END,
    CASE
        WHEN source_name = 'application-server-02'
        THEN 1200
        ELSE 45
    END,
    jsonb_build_object(
        'protocol', 'HTTP',
        'endpoint', '/health'
    )
FROM monitoring_sources
WHERE environment = 'production';

-- ------------------------------------------------------------
-- 17. INCIDENT ACKNOWLEDGEMENT AND INVESTIGATION
-- ------------------------------------------------------------

UPDATE incidents
SET status = 'ACKNOWLEDGED',
    assigned_to = (
        SELECT user_id
        FROM monitoring_users
        WHERE username = 'operations_engineer'
    )
WHERE incident_id = (
    SELECT incident_id
    FROM incidents
    WHERE status = 'OPEN'
    ORDER BY created_at
    LIMIT 1
);

UPDATE incidents
SET status = 'INVESTIGATING'
WHERE incident_id = (
    SELECT incident_id
    FROM incidents
    WHERE status = 'ACKNOWLEDGED'
    ORDER BY created_at
    LIMIT 1
);

-- ------------------------------------------------------------
-- 18. RETRIEVAL QUERIES
-- ------------------------------------------------------------

-- Latest observation per metric and source.
SELECT *
FROM latest_metric_dashboard
ORDER BY metric_name, source_name;

-- Active alerts.
SELECT *
FROM active_alert_dashboard
ORDER BY severity DESC, first_triggered_at;

-- Incident queue.
SELECT *
FROM incident_dashboard
ORDER BY
    CASE severity
        WHEN 'CRITICAL' THEN 1
        WHEN 'WARNING' THEN 2
        ELSE 3
    END,
    created_at;

-- ------------------------------------------------------------
-- 19. TIME-SERIES AGGREGATION
-- ------------------------------------------------------------

SELECT
    md.metric_name,
    s.source_name,
    COUNT(*) AS observation_count,
    MIN(m.metric_value) AS minimum_value,
    MAX(m.metric_value) AS maximum_value,
    ROUND(AVG(m.metric_value)::NUMERIC, 3) AS average_value,
    ROUND(
        PERCENTILE_CONT(0.95)
        WITHIN GROUP (ORDER BY m.metric_value)::NUMERIC,
        3
    ) AS p95_value
FROM monitoring_metrics m
JOIN metric_definitions md
    ON md.metric_id = m.metric_id
JOIN monitoring_sources s
    ON s.source_id = m.source_id
WHERE m.observed_at >= NOW() - INTERVAL '24 hours'
GROUP BY md.metric_name, s.source_name
ORDER BY md.metric_name, s.source_name;

-- ------------------------------------------------------------
-- 20. RULE VALIDATION
-- ------------------------------------------------------------

SELECT
    r.rule_name,
    md.metric_name,
    r.comparison,
    r.threshold,
    r.required_samples,
    latest.metric_value,
    evaluate_threshold(
        latest.metric_value,
        r.threshold,
        r.comparison
    ) AS latest_sample_exceeds_threshold
FROM alert_rules r
JOIN metric_definitions md
    ON md.metric_id = r.metric_id
LEFT JOIN LATERAL (
    SELECT metric_value
    FROM monitoring_metrics m
    WHERE m.metric_id = r.metric_id
    ORDER BY m.observed_at DESC, m.observation_id DESC
    LIMIT 1
) latest ON TRUE;

-- ------------------------------------------------------------
-- 21. INCIDENT PERFORMANCE REPORT
-- ------------------------------------------------------------

SELECT
    incident_id,
    incident_title,
    severity,
    status,
    created_at,
    acknowledged_at,
    resolved_at,
    ROUND(
        EXTRACT(EPOCH FROM (
            COALESCE(resolved_at, NOW()) - created_at
        ))::NUMERIC / 60,
        2
    ) AS elapsed_minutes
FROM incidents
ORDER BY created_at DESC;

-- ------------------------------------------------------------
-- 22. FAILURE AND ELIGIBILITY QUERIES
-- ------------------------------------------------------------

-- Identify unhealthy production sources.
SELECT
    s.source_name,
    COUNT(*) FILTER (
        WHERE c.status = 'FAIL'
    ) AS failed_checks,
    COUNT(*) FILTER (
        WHERE c.status = 'DEGRADED'
    ) AS degraded_checks
FROM monitoring_sources s
LEFT JOIN status_checks c
    ON c.source_id = s.source_id
   AND c.checked_at >= NOW() - INTERVAL '1 hour'
WHERE s.environment = 'production'
GROUP BY s.source_name
HAVING COUNT(*) FILTER (
    WHERE c.status IN ('FAIL', 'DEGRADED')
) > 0;

-- Incident assignment eligibility.
-- Only active operators, engineers, and administrators are eligible.
SELECT
    u.user_id,
    u.username,
    u.role
FROM monitoring_users u
WHERE u.active = TRUE
  AND u.role IN ('OPERATOR', 'ENGINEER', 'ADMIN');

-- ------------------------------------------------------------
-- 23. DASHBOARD HEALTH AGGREGATION
-- ------------------------------------------------------------

WITH metric_health AS (
    SELECT
        s.source_name,
        md.metric_name,
        m.metric_value,
        r.threshold,
        r.comparison,
        r.severity,
        evaluate_threshold(
            m.metric_value,
            r.threshold,
            r.comparison
        ) AS breached
    FROM monitoring_metrics m
    JOIN monitoring_sources s
        ON s.source_id = m.source_id
    JOIN metric_definitions md
        ON md.metric_id = m.metric_id
    JOIN alert_rules r
        ON r.metric_id = m.metric_id
       AND r.enabled = TRUE
    WHERE m.observed_at = (
        SELECT MAX(recent.observed_at)
        FROM monitoring_metrics recent
        WHERE recent.metric_id = m.metric_id
          AND recent.source_id = m.source_id
    )
)
SELECT
    source_name,
    COUNT(*) AS monitored_metrics,
    COUNT(*) FILTER (WHERE breached) AS breached_metrics,
    COUNT(*) FILTER (
        WHERE breached AND severity = 'CRITICAL'
    ) AS critical_breaches
FROM metric_health
GROUP BY source_name
ORDER BY critical_breaches DESC, breached_metrics DESC;

-- ------------------------------------------------------------
-- 24. ATOMIC INCIDENT RESOLUTION EXAMPLE
-- ------------------------------------------------------------

-- Resolve only an incident with no remaining active alerts.
-- The transaction ensures the eligibility check and update
-- occur together.
DO $$
DECLARE
    v_incident_id BIGINT;
BEGIN
    SELECT incident_id
    INTO v_incident_id
    FROM incidents
    WHERE status IN (
        'OPEN',
        'ACKNOWLEDGED',
        'INVESTIGATING'
    )
      AND NOT EXISTS (
          SELECT 1
          FROM alerts a
          WHERE a.incident_id = incidents.incident_id
            AND a.status = 'FIRING'
      )
    ORDER BY created_at
    LIMIT 1
    FOR UPDATE;

    IF v_incident_id IS NOT NULL THEN
        UPDATE incidents
        SET status = 'RESOLVED',
            resolution = 'No active alerts remain'
        WHERE incident_id = v_incident_id;
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- 25. EXPLICIT VALIDATION FAILURE DEMONSTRATION
-- ------------------------------------------------------------

-- These statements are intentionally commented out because
-- they should fail their constraints.
--
-- INSERT INTO metric_definitions(metric_name, unit, metric_type)
-- VALUES ('invalid_metric', '%', 'UNKNOWN');
--
-- CALL ingest_metric('unknown_metric',
--                    'application-server-01', 10);
--
-- CALL ingest_metric('cpu_usage',
--                    'application-server-01', 'NaN'::FLOAT8);
--
-- INSERT INTO dashboards(dashboard_name, refresh_seconds)
-- VALUES ('Invalid Dashboard', 1);

COMMIT;

-- ------------------------------------------------------------
-- 26. FINAL OPERATIONAL REPORT
-- ------------------------------------------------------------

SELECT
    (SELECT COUNT(*) FROM monitoring_metrics)
        AS total_metric_observations,
    (SELECT COUNT(*) FROM alerts)
        AS total_alerts,
    (SELECT COUNT(*) FROM alerts WHERE status = 'FIRING')
        AS active_alerts,
    (SELECT COUNT(*) FROM incidents)
        AS total_incidents,
    (SELECT COUNT(*) FROM incidents
        WHERE status <> 'RESOLVED')
        AS unresolved_incidents,
    (SELECT COUNT(*) FROM status_checks
        WHERE status = 'FAIL')
        AS failed_status_checks;
