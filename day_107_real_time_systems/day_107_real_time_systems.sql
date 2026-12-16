/*
===============================================================================
REAL-TIME EVENT STREAMING HUB
PostgreSQL 15+

Features:
1. Persistent event storage.
2. Automatic event sequence generation.
3. Event validation.
4. Event broadcasting through LISTEN / NOTIFY.
5. Subscriber registration and lifecycle management.
6. Event replay using sequence identifiers.
7. Server-Sent Events payload formatting.
8. JSON-based WebSocket message envelopes.
9. Event retention and operational statistics.

Execute:
    psql -U postgres -d streaming_db -f streaming_hub.sql

PostgreSQL LISTEN / NOTIFY provides notification signaling.
Clients retrieve persistent event data through SQL queries.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS realtime;

CREATE SEQUENCE IF NOT EXISTS realtime.event_id_seq
    AS BIGINT
    START WITH 1
    INCREMENT BY 1
    MINVALUE 1
    NO CYCLE;


-- 1. Persistent event storage.

CREATE TABLE IF NOT EXISTS realtime.events (
    event_id BIGINT PRIMARY KEY
        DEFAULT nextval('realtime.event_id_seq'),

    event_type VARCHAR(100) NOT NULL,

    event_data JSONB NOT NULL,

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    CONSTRAINT valid_event_type
        CHECK (
            length(event_type) BETWEEN 1 AND 100
            AND event_type ~ '^[a-zA-Z0-9_.-]+$'
        ),

    CONSTRAINT valid_event_data
        CHECK (
            jsonb_typeof(event_data) = 'object'
        ),

    CONSTRAINT valid_event_size
        CHECK (
            octet_length(event_data::text) <= 65536
        )
);


-- 2. Indexes for event replay and event-type filtering.

CREATE INDEX IF NOT EXISTS idx_events_created_at
    ON realtime.events (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_events_type
    ON realtime.events (event_type);

CREATE INDEX IF NOT EXISTS idx_events_data
    ON realtime.events USING GIN (event_data);


-- 3. Subscriber registry.

CREATE TABLE IF NOT EXISTS realtime.subscribers (
    subscriber_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    subscriber_name VARCHAR(150) NOT NULL,

    protocol VARCHAR(20) NOT NULL,

    last_event_id BIGINT NOT NULL DEFAULT 0,

    connected_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    last_seen_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    active BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT valid_protocol
        CHECK (protocol IN ('websocket', 'sse')),

    CONSTRAINT valid_cursor
        CHECK (last_event_id >= 0)
);


-- 4. Event notification trigger.
-- Notifications contain only event identifiers.
-- The full event remains available in the events table.

CREATE OR REPLACE FUNCTION realtime.notify_new_event()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM pg_notify(
        'realtime_events',
        json_build_object(
            'event_id', NEW.event_id,
            'event_type', NEW.event_type
        )::text
    );

    RETURN NEW;
END;
$$;


DROP TRIGGER IF EXISTS trg_notify_new_event
    ON realtime.events;

CREATE TRIGGER trg_notify_new_event
AFTER INSERT ON realtime.events
FOR EACH ROW
EXECUTE FUNCTION realtime.notify_new_event();


-- 5. Publish a new event.

CREATE OR REPLACE FUNCTION realtime.publish_event(
    p_event_type VARCHAR(100),
    p_event_data JSONB
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_event_id BIGINT;
BEGIN
    IF p_event_type IS NULL
       OR length(p_event_type) NOT BETWEEN 1 AND 100
       OR p_event_type !~ '^[a-zA-Z0-9_.-]+$'
    THEN
        RAISE EXCEPTION 'Invalid event type.';
    END IF;

    IF p_event_data IS NULL
       OR jsonb_typeof(p_event_data) <> 'object'
    THEN
        RAISE EXCEPTION 'Event data must be a JSON object.';
    END IF;

    IF octet_length(p_event_data::text) > 65536 THEN
        RAISE EXCEPTION 'Event payload exceeds 64 KB.';
    END IF;

    INSERT INTO realtime.events (
        event_type,
        event_data
    )
    VALUES (
        p_event_type,
        p_event_data
    )
    RETURNING event_id INTO v_event_id;

    RETURN v_event_id;
END;
$$;


-- 6. Register a subscriber.

CREATE OR REPLACE FUNCTION realtime.register_subscriber(
    p_name VARCHAR(150),
    p_protocol VARCHAR(20)
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_subscriber_id UUID;
BEGIN
    IF p_name IS NULL
       OR length(trim(p_name)) = 0
       OR length(p_name) > 150
    THEN
        RAISE EXCEPTION 'Invalid subscriber name.';
    END IF;

    IF p_protocol NOT IN ('websocket', 'sse') THEN
        RAISE EXCEPTION 'Unsupported streaming protocol.';
    END IF;

    INSERT INTO realtime.subscribers (
        subscriber_name,
        protocol
    )
    VALUES (
        p_name,
        p_protocol
    )
    RETURNING subscriber_id INTO v_subscriber_id;

    RETURN v_subscriber_id;
END;
$$;


-- 7. Retrieve events after a specified event identifier.
-- This function supports reconnect and replay operations.

CREATE OR REPLACE FUNCTION realtime.replay_events(
    p_last_event_id BIGINT DEFAULT 0,
    p_limit INTEGER DEFAULT 100
)
RETURNS TABLE (
    event_id BIGINT,
    event_type VARCHAR(100),
    event_data JSONB,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_last_event_id < 0 THEN
        RAISE EXCEPTION 'Invalid event cursor.';
    END IF;

    IF p_limit NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Limit must be between 1 and 1000.';
    END IF;

    RETURN QUERY
    SELECT
        e.event_id,
        e.event_type,
        e.event_data,
        e.created_at
    FROM realtime.events AS e
    WHERE e.event_id > p_last_event_id
    ORDER BY e.event_id
    LIMIT p_limit;
END;
$$;


-- 8. Produce a WebSocket-compatible JSON message envelope.

CREATE OR REPLACE FUNCTION realtime.websocket_message(
    p_event_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_message JSONB;
BEGIN
    SELECT jsonb_build_object(
        'id', e.event_id,
        'type', e.event_type,
        'data', e.event_data,
        'timestamp', e.created_at
    )
    INTO v_message
    FROM realtime.events AS e
    WHERE e.event_id = p_event_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Event % does not exist.', p_event_id;
    END IF;

    RETURN v_message;
END;
$$;


-- 9. Produce a Server-Sent Events message.

CREATE OR REPLACE FUNCTION realtime.sse_message(
    p_event_id BIGINT
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_event RECORD;
BEGIN
    SELECT
        e.event_id,
        e.event_type,
        e.event_data
    INTO v_event
    FROM realtime.events AS e
    WHERE e.event_id = p_event_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Event % does not exist.', p_event_id;
    END IF;

    RETURN
        'id: ' || v_event.event_id || E'\n' ||
        'event: ' || v_event.event_type || E'\n' ||
        'data: ' || v_event.event_data::text || E'\n\n';
END;
$$;


-- 10. Update subscriber cursor after successful delivery.

CREATE OR REPLACE FUNCTION realtime.update_subscriber_cursor(
    p_subscriber_id UUID,
    p_event_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_event_id < 0 THEN
        RAISE EXCEPTION 'Invalid event identifier.';
    END IF;

    UPDATE realtime.subscribers
    SET
        last_event_id = p_event_id,
        last_seen_at = clock_timestamp()
    WHERE subscriber_id = p_subscriber_id
      AND active = TRUE
      AND last_event_id <= p_event_id;

    RETURN FOUND;
END;
$$;


-- 11. Disconnect a subscriber.

CREATE OR REPLACE FUNCTION realtime.disconnect_subscriber(
    p_subscriber_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE realtime.subscribers
    SET
        active = FALSE,
        last_seen_at = clock_timestamp()
    WHERE subscriber_id = p_subscriber_id
      AND active = TRUE;

    RETURN FOUND;
END;
$$;


-- 12. Operational statistics.

CREATE OR REPLACE VIEW realtime.streaming_statistics AS
SELECT
    (SELECT COUNT(*) FROM realtime.events) AS total_events,

    (SELECT COUNT(*) FROM realtime.subscribers
     WHERE active = TRUE) AS active_subscribers,

    (SELECT COUNT(*) FROM realtime.subscribers
     WHERE protocol = 'websocket' AND active = TRUE)
        AS websocket_subscribers,

    (SELECT COUNT(*) FROM realtime.subscribers
     WHERE protocol = 'sse' AND active = TRUE)
        AS sse_subscribers,

    (SELECT MAX(event_id) FROM realtime.events)
        AS latest_event_id;


-- 13. Sample events.

SELECT realtime.publish_event(
    'system.status',
    '{"status":"online"}'::JSONB
);

SELECT realtime.publish_event(
    'sensor.temperature',
    '{"value":26.5,"unit":"C"}'::JSONB
);

SELECT realtime.publish_event(
    'sensor.humidity',
    '{"value":62,"unit":"%"}'::JSONB
);

SELECT realtime.publish_event(
    'system.alert',
    '{"level":"info","message":"All systems operational"}'::JSONB
);


-- 14. Sample subscriber registration.

SELECT realtime.register_subscriber(
    'WebSocket Client 1',
    'websocket'
);

SELECT realtime.register_subscriber(
    'SSE Client 1',
    'sse'
);


COMMIT;


-- 15. Example operational queries.
-- Execute these separately after the installation script.

-- Replay events after ID 2:
-- SELECT * FROM realtime.replay_events(2, 100);

-- Retrieve WebSocket message:
-- SELECT realtime.websocket_message(1);

-- Retrieve SSE message:
-- SELECT realtime.sse_message(1);

-- Check streaming statistics:
-- SELECT * FROM realtime.streaming_statistics;

-- Monitor new event notifications:
-- LISTEN realtime_events;
-- SELECT pg_sleep(30);

-- Disconnect a subscriber:
-- SELECT realtime.disconnect_subscriber(
--     '00000000-0000-0000-0000-000000000000'::UUID
-- );
