-- ============================================================
-- DISTRIBUTED TRACING MANAGEMENT DATABASE
-- PostgreSQL 15+
--
-- Domain:
-- Distributed requests, trace identifiers, spans, services,
-- parent-child relationships, propagation, sampling, and errors.
--
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS observability;

SET search_path TO observability, public;

-- ============================================================
-- 1. ENUM TYPES
-- ============================================================

CREATE TYPE span_status AS ENUM (
    'UNSET',
    'OK',
    'ERROR'
);

CREATE TYPE sampling_decision AS ENUM (
    'SAMPLED',
    'NOT_SAMPLED',
    'DEFERRED'
);

CREATE TYPE trace_state AS ENUM (
    'ACTIVE',
    'COMPLETED',
    'ERROR',
    'EXPIRED'
);

-- ============================================================
-- 2. SERVICES
-- ============================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_name VARCHAR(128) NOT NULL UNIQUE,

    environment VARCHAR(64) NOT NULL,

    version VARCHAR(64) NOT NULL,

    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_service_name
        CHECK (length(trim(service_name)) > 0)
);

-- ============================================================
-- 3. TRACES
-- A trace represents one distributed request execution.
-- ============================================================

CREATE TABLE traces (
    trace_id CHAR(32) PRIMARY KEY,

    root_span_id CHAR(16),

    state trace_state NOT NULL DEFAULT 'ACTIVE',

    sampling sampling_decision NOT NULL DEFAULT 'SAMPLED',

    trace_flags SMALLINT NOT NULL DEFAULT 1,

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    request_method VARCHAR(16),

    request_path VARCHAR(512),

    correlation_reference VARCHAR(128),

    CONSTRAINT valid_trace_id
        CHECK (trace_id ~ '^[0-9a-f]{32}$'
               AND trace_id <> repeat('0', 32)),

    CONSTRAINT valid_trace_flags
        CHECK (trace_flags BETWEEN 0 AND 255),

    CONSTRAINT valid_trace_timestamps
        CHECK (completed_at IS NULL OR completed_at >= started_at),

    CONSTRAINT valid_sampling_flags
        CHECK (
            (sampling = 'SAMPLED' AND (trace_flags & 1) = 1)
            OR
            (sampling = 'NOT_SAMPLED' AND (trace_flags & 1) = 0)
            OR
            sampling = 'DEFERRED'
        )
);

-- ============================================================
-- 4. SPANS
-- A span represents one operation inside a trace.
-- ============================================================

CREATE TABLE spans (
    span_id CHAR(16) PRIMARY KEY,

    trace_id CHAR(32) NOT NULL
        REFERENCES traces(trace_id)
        ON DELETE CASCADE,

    parent_span_id CHAR(16),

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    operation_name VARCHAR(128) NOT NULL,

    status span_status NOT NULL DEFAULT 'UNSET',

    started_at TIMESTAMPTZ NOT NULL,

    ended_at TIMESTAMPTZ,

    duration_ms NUMERIC(16, 6)
        GENERATED ALWAYS AS (
            CASE
                WHEN ended_at IS NOT NULL
                THEN EXTRACT(EPOCH FROM (ended_at - started_at)) * 1000
                ELSE NULL
            END
        ) STORED,

    error_type VARCHAR(128),

    error_message VARCHAR(512),

    CONSTRAINT valid_span_id
        CHECK (span_id ~ '^[0-9a-f]{16}$'
               AND span_id <> repeat('0', 16)),

    CONSTRAINT valid_parent_span_id
        CHECK (
            parent_span_id IS NULL
            OR (
                parent_span_id ~ '^[0-9a-f]{16}$'
                AND parent_span_id <> repeat('0', 16)
                AND parent_span_id <> span_id
            )
        ),

    CONSTRAINT valid_operation_name
        CHECK (length(trim(operation_name)) > 0),

    CONSTRAINT valid_span_timestamps
        CHECK (ended_at IS NULL OR ended_at >= started_at),

    CONSTRAINT valid_error_state
        CHECK (
            status = 'ERROR'
            OR (error_type IS NULL AND error_message IS NULL)
        )
);

-- The parent must exist within the same trace.
-- A deferred foreign key permits insertion of related spans
-- in a transaction without requiring a particular insertion order.

ALTER TABLE spans
ADD CONSTRAINT span_parent_same_trace_fk
FOREIGN KEY (trace_id, parent_span_id)
REFERENCES spans(trace_id, span_id)
DEFERRABLE INITIALLY DEFERRED;

CREATE UNIQUE INDEX one_root_span_per_trace
ON spans(trace_id)
WHERE parent_span_id IS NULL;

ALTER TABLE traces
ADD CONSTRAINT trace_root_span_fk
FOREIGN KEY (trace_id, root_span_id)
REFERENCES spans(trace_id, span_id)
DEFERRABLE INITIALLY DEFERRED;

-- ============================================================
-- 5. SPAN ATTRIBUTES
-- Attributes describe operation metadata.
-- ============================================================

CREATE TABLE span_attributes (
    attribute_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    span_id CHAR(16) NOT NULL
        REFERENCES spans(span_id)
        ON DELETE CASCADE,

    attribute_key VARCHAR(128) NOT NULL,

    attribute_value TEXT NOT NULL,

    CONSTRAINT unique_span_attribute
        UNIQUE(span_id, attribute_key),

    CONSTRAINT valid_attribute_key
        CHECK (length(trim(attribute_key)) > 0)
);

-- ============================================================
-- 6. SPAN EVENTS
-- Events represent significant points during span execution.
-- ============================================================

CREATE TABLE span_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    span_id CHAR(16) NOT NULL
        REFERENCES spans(span_id)
        ON DELETE CASCADE,

    event_name VARCHAR(128) NOT NULL,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    event_attributes JSONB NOT NULL DEFAULT '{}'::jsonb,

    CONSTRAINT valid_event_attributes
        CHECK (jsonb_typeof(event_attributes) = 'object')
);

-- ============================================================
-- 7. PROPAGATION RECORDS
-- Records incoming and outgoing W3C trace context headers.
-- ============================================================

CREATE TABLE propagation_records (
    propagation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    trace_id CHAR(32) NOT NULL
        REFERENCES traces(trace_id)
        ON DELETE CASCADE,

    source_span_id CHAR(16) NOT NULL
        REFERENCES spans(span_id)
        ON DELETE CASCADE,

    target_service_id BIGINT
        REFERENCES services(service_id),

    direction VARCHAR(8) NOT NULL,

    traceparent VARCHAR(128) NOT NULL,

    tracestate VARCHAR(512),

    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_propagation_direction
        CHECK (direction IN ('INBOUND', 'OUTBOUND')),

    CONSTRAINT valid_traceparent
        CHECK (
            traceparent ~
            '^00-[0-9a-f]{32}-[0-9a-f]{16}-[0-9a-f]{2}$'
        )
);

-- ============================================================
-- 8. SAMPLING POLICIES
-- ============================================================

CREATE TABLE sampling_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    service_id BIGINT NOT NULL
        REFERENCES services(service_id),

    policy_name VARCHAR(128) NOT NULL,

    sampling_rate NUMERIC(5, 4) NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_sampling_rate
        CHECK (sampling_rate BETWEEN 0 AND 1),

    UNIQUE(service_id, policy_name)
);

-- ============================================================
-- 9. PERFORMANCE INDEXES
-- ============================================================

CREATE INDEX idx_spans_trace
ON spans(trace_id);

CREATE INDEX idx_spans_parent
ON spans(trace_id, parent_span_id);

CREATE INDEX idx_spans_service_time
ON spans(service_id, started_at DESC);

CREATE INDEX idx_spans_status
ON spans(status)
WHERE status = 'ERROR';

CREATE INDEX idx_traces_started
ON traces(started_at DESC);

CREATE INDEX idx_traces_active
ON traces(state, started_at DESC);

CREATE INDEX idx_events_span_time
ON span_events(span_id, occurred_at);

CREATE INDEX idx_attributes_key_value
ON span_attributes(attribute_key, attribute_value);

CREATE INDEX idx_propagation_trace
ON propagation_records(trace_id, recorded_at DESC);

CREATE INDEX idx_event_json
ON span_events USING GIN(event_attributes);

-- ============================================================
-- 10. SPAN VALIDATION TRIGGER
-- Prevents updates that would create invalid lifecycle states.
-- ============================================================

CREATE OR REPLACE FUNCTION validate_span_lifecycle()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.ended_at IS NOT NULL AND
       NEW.ended_at < NEW.started_at THEN
        RAISE EXCEPTION 'Span end precedes span start';
    END IF;

    IF OLD.ended_at IS NOT NULL AND
       NEW.ended_at IS DISTINCT FROM OLD.ended_at THEN
        RAISE EXCEPTION 'Completed spans cannot be reopened';
    END IF;

    IF NEW.parent_span_id = NEW.span_id THEN
        RAISE EXCEPTION 'Span cannot be its own parent';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_span_lifecycle
BEFORE UPDATE ON spans
FOR EACH ROW
EXECUTE FUNCTION validate_span_lifecycle();

-- ============================================================
-- 11. TRACE STATE MANAGEMENT
-- ============================================================

CREATE OR REPLACE FUNCTION complete_trace(
    p_trace_id CHAR(32)
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_open_spans BIGINT;
    v_root_count BIGINT;
    v_has_errors BOOLEAN;
BEGIN
    SELECT COUNT(*)
    INTO v_open_spans
    FROM spans
    WHERE trace_id = p_trace_id
      AND ended_at IS NULL;

    IF v_open_spans > 0 THEN
        RAISE EXCEPTION
            'Cannot complete trace: % spans remain active',
            v_open_spans;
    END IF;

    SELECT COUNT(*)
    INTO v_root_count
    FROM spans
    WHERE trace_id = p_trace_id
      AND parent_span_id IS NULL;

    IF v_root_count <> 1 THEN
        RAISE EXCEPTION 'Trace must contain exactly one root span';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM spans
        WHERE trace_id = p_trace_id
          AND status = 'ERROR'
    )
    INTO v_has_errors;

    UPDATE traces
    SET
        state = CASE
            WHEN v_has_errors THEN 'ERROR'::trace_state
            ELSE 'COMPLETED'::trace_state
        END,
        completed_at = NOW()
    WHERE trace_id = p_trace_id
      AND state = 'ACTIVE';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Trace not found or already completed';
    END IF;
END;
$$;

-- ============================================================
-- 12. TRACE TREE VIEW
-- ============================================================

CREATE OR REPLACE VIEW trace_tree AS
WITH RECURSIVE hierarchy AS (
    SELECT
        s.trace_id,
        s.span_id,
        s.parent_span_id,
        s.service_id,
        s.operation_name,
        s.status,
        s.started_at,
        s.ended_at,
        s.duration_ms,
        0 AS depth,
        ARRAY[s.span_id] AS path
    FROM spans s
    WHERE s.parent_span_id IS NULL

    UNION ALL

    SELECT
        child.trace_id,
        child.span_id,
        child.parent_span_id,
        child.service_id,
        child.operation_name,
        child.status,
        child.started_at,
        child.ended_at,
        child.duration_ms,
        parent.depth + 1,
        parent.path || child.span_id
    FROM spans child
    JOIN hierarchy parent
      ON child.trace_id = parent.trace_id
     AND child.parent_span_id = parent.span_id
    WHERE NOT child.span_id = ANY(parent.path)
)
SELECT
    h.trace_id,
    h.span_id,
    h.parent_span_id,
    sv.service_name,
    h.operation_name,
    h.depth,
    h.status,
    h.started_at,
    h.ended_at,
    h.duration_ms
FROM hierarchy h
JOIN services sv
  ON sv.service_id = h.service_id;

-- ============================================================
-- 13. SERVICE PERFORMANCE REPORT
-- ============================================================

CREATE OR REPLACE VIEW service_performance AS
SELECT
    sv.service_name,
    COUNT(*) AS total_spans,
    COUNT(*) FILTER (WHERE s.status = 'ERROR') AS error_spans,
    ROUND(
        AVG(s.duration_ms)::NUMERIC,
        3
    ) AS average_duration_ms,
    ROUND(
        MAX(s.duration_ms)::NUMERIC,
        3
    ) AS maximum_duration_ms,
    ROUND(
        PERCENTILE_CONT(0.95)
        WITHIN GROUP (ORDER BY s.duration_ms)::NUMERIC,
        3
    ) AS p95_duration_ms
FROM spans s
JOIN services sv
    ON sv.service_id = s.service_id
WHERE s.ended_at IS NOT NULL
GROUP BY sv.service_name;

-- ============================================================
-- 14. SAMPLE SERVICE REGISTRATION
-- ============================================================

INSERT INTO services (
    service_name,
    environment,
    version
)
VALUES
    ('api-gateway', 'production', '2.1.0'),
    ('order-service', 'production', '3.4.0'),
    ('inventory-service', 'production', '1.8.0'),
    ('payment-service', 'production', '2.5.0');

INSERT INTO sampling_policies (
    service_id,
    policy_name,
    sampling_rate
)
SELECT
    service_id,
    'production-default',
    CASE service_name
        WHEN 'api-gateway' THEN 0.25
        WHEN 'order-service' THEN 0.50
        WHEN 'inventory-service' THEN 0.25
        WHEN 'payment-service' THEN 1.00
    END
FROM services;

-- ============================================================
-- 15. SAMPLE DISTRIBUTED TRACE
-- ============================================================

DO $$
DECLARE
    v_trace CHAR(32) := 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

    v_root CHAR(16) := '1111111111111111';
    v_order CHAR(16) := '2222222222222222';
    v_inventory CHAR(16) := '3333333333333333';
    v_payment CHAR(16) := '4444444444444444';

    v_gateway BIGINT;
    v_order_service BIGINT;
    v_inventory_service BIGINT;
    v_payment_service BIGINT;
BEGIN

    SELECT service_id INTO v_gateway
    FROM services WHERE service_name = 'api-gateway';

    SELECT service_id INTO v_order_service
    FROM services WHERE service_name = 'order-service';

    SELECT service_id INTO v_inventory_service
    FROM services WHERE service_name = 'inventory-service';

    SELECT service_id INTO v_payment_service
    FROM services WHERE service_name = 'payment-service';

    INSERT INTO traces (
        trace_id,
        root_span_id,
        state,
        sampling,
        trace_flags,
        request_method,
        request_path
    )
    VALUES (
        v_trace,
        v_root,
        'ACTIVE',
        'SAMPLED',
        1,
        'POST',
        '/api/orders'
    );

    INSERT INTO spans (
        span_id,
        trace_id,
        parent_span_id,
        service_id,
        operation_name,
        started_at,
        ended_at
    )
    VALUES (
        v_root,
        v_trace,
        NULL,
        v_gateway,
        'http.server.request',
        NOW() - INTERVAL '150 milliseconds',
        NOW()
    );

    INSERT INTO spans (
        span_id,
        trace_id,
        parent_span_id,
        service_id,
        operation_name,
        started_at,
        ended_at
    )
    VALUES
    (
        v_order,
        v_trace,
        v_root,
        v_order_service,
        'order.create',
        NOW() - INTERVAL '130 milliseconds',
        NOW() - INTERVAL '5 milliseconds'
    ),
    (
        v_inventory,
        v_trace,
        v_order,
        v_inventory_service,
        'inventory.reserve',
        NOW() - INTERVAL '100 milliseconds',
        NOW() - INTERVAL '70 milliseconds'
    ),
    (
        v_payment,
        v_trace,
        v_order,
        v_payment_service,
        'payment.authorize',
        NOW() - INTERVAL '60 milliseconds',
        NOW() - INTERVAL '10 milliseconds'
    );

    INSERT INTO span_attributes (
        span_id,
        attribute_key,
        attribute_value
    )
    VALUES
        (v_root, 'http.method', 'POST'),
        (v_root, 'http.route', '/api/orders'),
        (v_order, 'order.id', 'ORD-1001'),
        (v_inventory, 'inventory.operation', 'reserve'),
        (v_payment, 'payment.provider', 'internal');

    INSERT INTO span_events (
        span_id,
        event_name,
        event_attributes
    )
    VALUES
        (v_root, 'request.accepted', '{"method":"POST"}'),
        (v_order, 'order.validated', '{"valid":true}'),
        (v_inventory, 'inventory.reserved', '{"quantity":2}'),
        (v_payment, 'payment.authorized', '{"currency":"INR"}');

    INSERT INTO propagation_records (
        trace_id,
        source_span_id,
        target_service_id,
        direction,
        traceparent
    )
    VALUES
    (
        v_trace,
        v_root,
        v_order_service,
        'OUTBOUND',
        '00-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-1111111111111111-01'
    );

    PERFORM complete_trace(v_trace);
END;
$$;

-- ============================================================
-- 16. SAMPLE ERROR TRACE
-- ============================================================

DO $$
DECLARE
    v_trace CHAR(32) := 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    v_root CHAR(16) := '5555555555555555';
    v_payment CHAR(16) := '6666666666666666';
    v_gateway BIGINT;
    v_payment_service BIGINT;
BEGIN
    SELECT service_id INTO v_gateway
    FROM services WHERE service_name = 'api-gateway';

    SELECT service_id INTO v_payment_service
    FROM services WHERE service_name = 'payment-service';

    INSERT INTO traces (
        trace_id,
        root_span_id,
        state,
        sampling,
        trace_flags,
        request_method,
        request_path
    )
    VALUES (
        v_trace,
        v_root,
        'ACTIVE',
        'SAMPLED',
        1,
        'POST',
        '/api/payments'
    );

    INSERT INTO spans (
        span_id,
        trace_id,
        parent_span_id,
        service_id,
        operation_name,
        status,
        started_at,
        ended_at
    )
    VALUES (
        v_root,
        v_trace,
        NULL,
        v_gateway,
        'http.server.request',
        'OK',
        NOW() - INTERVAL '80 milliseconds',
        NOW()
    );

    INSERT INTO spans (
        span_id,
        trace_id,
        parent_span_id,
        service_id,
        operation_name,
        status,
        started_at,
        ended_at,
        error_type,
        error_message
    )
    VALUES (
        v_payment,
        v_trace,
        v_root,
        v_payment_service,
        'payment.authorize',
        'ERROR',
        NOW() - INTERVAL '70 milliseconds',
        NOW() - INTERVAL '5 milliseconds',
        'PaymentTimeoutException',
        'Payment provider request timed out'
    );

    PERFORM complete_trace(v_trace);
END;
$$;

-- ============================================================
-- 17. TRACE RETRIEVAL
-- ============================================================

SELECT *
FROM trace_tree
WHERE trace_id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
ORDER BY depth, started_at;

-- ============================================================
-- 18. SERVICE LATENCY REPORTING
-- ============================================================

SELECT *
FROM service_performance
ORDER BY average_duration_ms DESC NULLS LAST;

-- ============================================================
-- 19. ERROR ANALYSIS
-- ============================================================

SELECT
    sv.service_name,
    s.operation_name,
    s.error_type,
    s.error_message,
    s.duration_ms,
    s.started_at
FROM spans s
JOIN services sv
    ON sv.service_id = s.service_id
WHERE s.status = 'ERROR'
ORDER BY s.started_at DESC;

-- ============================================================
-- 20. SLOW SPAN DETECTION
-- ============================================================

SELECT
    trace_id,
    span_id,
    operation_name,
    duration_ms
FROM spans
WHERE duration_ms > 40
ORDER BY duration_ms DESC;

-- ============================================================
-- 21. REQUEST-LEVEL LATENCY
-- ============================================================

SELECT
    t.trace_id,
    t.request_method,
    t.request_path,
    t.state,
    root.operation_name,
    root.duration_ms AS root_span_duration_ms,
    COUNT(child.span_id) AS total_spans,
    COUNT(*) FILTER (
        WHERE child.status = 'ERROR'
    ) AS failed_spans
FROM traces t
JOIN spans root
    ON root.trace_id = t.trace_id
   AND root.parent_span_id IS NULL
LEFT JOIN spans child
    ON child.trace_id = t.trace_id
GROUP BY
    t.trace_id,
    t.request_method,
    t.request_path,
    t.state,
    root.operation_name,
    root.duration_ms;

-- ============================================================
-- 22. PROPAGATION AUDIT
-- ============================================================

SELECT
    p.trace_id,
    source.operation_name AS source_operation,
    target.service_name AS target_service,
    p.direction,
    p.traceparent,
    p.recorded_at
FROM propagation_records p
JOIN spans source
    ON source.span_id = p.source_span_id
LEFT JOIN services target
    ON target.service_id = p.target_service_id
ORDER BY p.recorded_at DESC;

-- ============================================================
-- 23. INCOMPLETE TRACE DETECTION
-- ============================================================

SELECT
    t.trace_id,
    t.state,
    COUNT(s.span_id) FILTER (
        WHERE s.ended_at IS NULL
    ) AS active_spans
FROM traces t
LEFT JOIN spans s
    ON s.trace_id = t.trace_id
WHERE t.state = 'ACTIVE'
GROUP BY t.trace_id, t.state;

-- ============================================================
-- 24. ATTRIBUTE-BASED SEARCH
-- ============================================================

SELECT
    s.trace_id,
    s.span_id,
    s.operation_name,
    a.attribute_value AS order_id
FROM spans s
JOIN span_attributes a
    ON a.span_id = s.span_id
WHERE a.attribute_key = 'order.id'
  AND a.attribute_value = 'ORD-1001';

-- ============================================================
-- 25. SAMPLING POLICY EVALUATION
-- ============================================================

SELECT
    sv.service_name,
    sp.policy_name,
    sp.sampling_rate,
    sp.enabled
FROM sampling_policies sp
JOIN services sv
    ON sv.service_id = sp.service_id
WHERE sp.enabled = TRUE
ORDER BY sv.service_name;

COMMIT;
