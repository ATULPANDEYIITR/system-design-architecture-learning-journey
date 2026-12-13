/*
 * RATE LIMITING SYSTEM
 *
 * Supported algorithms:
 * 1. Token Bucket
 * 2. Leaky Bucket
 * 3. Sliding Window
 *
 * Timestamp unit: milliseconds.
 * Rate unit: requests per second.
 *
 * Each limiter_name represents an independent rate limiter.
 *
 * Execute this complete script in PostgreSQL.
 */

CREATE SCHEMA IF NOT EXISTS rate_limiting;

CREATE TABLE IF NOT EXISTS rate_limiting.limiter_state (
    limiter_name TEXT PRIMARY KEY,

    algorithm TEXT NOT NULL CHECK (
        algorithm IN ('token', 'leaky', 'sliding')
    ),

    capacity BIGINT NOT NULL CHECK (capacity > 0),

    window_ms BIGINT NOT NULL CHECK (window_ms > 0),

    refill_rate NUMERIC(30, 12) NOT NULL CHECK (
        refill_rate > 0
    ),

    tokens NUMERIC(30, 12) NOT NULL,

    water_level NUMERIC(30, 12) NOT NULL,

    last_timestamp_ms BIGINT,

    request_times BIGINT[] NOT NULL DEFAULT ARRAY[]::BIGINT[],

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (tokens >= 0),

    CHECK (water_level >= 0)
);


CREATE OR REPLACE FUNCTION rate_limiting.check_request(
    p_limiter_name TEXT,
    p_algorithm TEXT,
    p_capacity BIGINT,
    p_window_ms BIGINT,
    p_refill_rate NUMERIC,
    p_timestamp_ms BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_state rate_limiting.limiter_state%ROWTYPE;

    v_elapsed BIGINT;
    v_cutoff BIGINT;

    v_accepted BOOLEAN := FALSE;

    v_request_count BIGINT;

    v_new_tokens NUMERIC(30, 12);
    v_new_water NUMERIC(30, 12);

    v_new_requests BIGINT[];
BEGIN

    /*
     * Input validation.
     */

    IF p_limiter_name IS NULL
       OR LENGTH(TRIM(p_limiter_name)) = 0
       OR LENGTH(p_limiter_name) > 200 THEN

        RAISE EXCEPTION 'Invalid limiter name.';
    END IF;

    IF p_algorithm NOT IN ('token', 'leaky', 'sliding') THEN
        RAISE EXCEPTION 'Unsupported rate limiting algorithm.';
    END IF;

    IF p_capacity IS NULL OR p_capacity <= 0 THEN
        RAISE EXCEPTION 'Capacity must be positive.';
    END IF;

    IF p_window_ms IS NULL OR p_window_ms <= 0 THEN
        RAISE EXCEPTION 'Window must be positive.';
    END IF;

    IF p_refill_rate IS NULL
       OR p_refill_rate <= 0
       OR p_refill_rate::TEXT IN ('NaN', 'Infinity', '-Infinity') THEN

        RAISE EXCEPTION 'Refill rate must be finite and positive.';
    END IF;

    IF p_timestamp_ms IS NULL OR p_timestamp_ms < 0 THEN
        RAISE EXCEPTION 'Timestamp must be non-negative.';
    END IF;

    /*
     * Serialize requests for the same limiter.
     *
     * Transaction-level advisory locking protects the
     * initialization and update process.
     */

    PERFORM pg_advisory_xact_lock(
        hashtextextended(p_limiter_name, 0)
    );

    /*
     * Initialize limiter state when necessary.
     */

    INSERT INTO rate_limiting.limiter_state (
        limiter_name,
        algorithm,
        capacity,
        window_ms,
        refill_rate,
        tokens,
        water_level,
        last_timestamp_ms,
        request_times
    )
    VALUES (
        p_limiter_name,
        p_algorithm,
        p_capacity,
        p_window_ms,
        p_refill_rate,
        p_capacity,
        0,
        NULL,
        ARRAY[]::BIGINT[]
    )
    ON CONFLICT (limiter_name) DO NOTHING;

    SELECT *
    INTO STRICT v_state
    FROM rate_limiting.limiter_state
    WHERE limiter_name = p_limiter_name
    FOR UPDATE;

    /*
     * Prevent accidental configuration changes
     * without explicitly resetting the limiter.
     */

    IF v_state.algorithm <> p_algorithm
       OR v_state.capacity <> p_capacity
       OR v_state.window_ms <> p_window_ms
       OR v_state.refill_rate <> p_refill_rate THEN

        RAISE EXCEPTION
            'Limiter configuration mismatch. Use a new limiter name.';
    END IF;

    /*
     * Enforce chronological timestamps.
     */

    IF v_state.last_timestamp_ms IS NOT NULL
       AND p_timestamp_ms < v_state.last_timestamp_ms THEN

        RAISE EXCEPTION
            'Timestamps must be non-decreasing.';
    END IF;

    /*
     * TOKEN BUCKET
     *
     * Refill tokens according to elapsed time.
     * Maximum available tokens equals capacity.
     */

    IF p_algorithm = 'token' THEN

        IF v_state.last_timestamp_ms IS NULL THEN
            v_new_tokens := p_capacity;
        ELSE
            v_elapsed :=
                p_timestamp_ms - v_state.last_timestamp_ms;

            v_new_tokens := LEAST(
                p_capacity::NUMERIC,
                v_state.tokens +
                (
                    p_refill_rate *
                    v_elapsed::NUMERIC / 1000
                )
            );
        END IF;

        IF v_new_tokens >= 1 THEN
            v_new_tokens := v_new_tokens - 1;
            v_accepted := TRUE;
        END IF;

        UPDATE rate_limiting.limiter_state
        SET
            tokens = v_new_tokens,
            last_timestamp_ms = p_timestamp_ms,
            updated_at = NOW()
        WHERE limiter_name = p_limiter_name;

    /*
     * LEAKY BUCKET
     *
     * Existing queued requests drain continuously.
     * New requests are rejected when the queue is full.
     */

    ELSIF p_algorithm = 'leaky' THEN

        IF v_state.last_timestamp_ms IS NULL THEN
            v_new_water := 0;
        ELSE
            v_elapsed :=
                p_timestamp_ms - v_state.last_timestamp_ms;

            v_new_water := GREATEST(
                0,
                v_state.water_level -
                (
                    p_refill_rate *
                    v_elapsed::NUMERIC / 1000
                )
            );
        END IF;

        IF v_new_water + 1 <= p_capacity THEN
            v_new_water := v_new_water + 1;
            v_accepted := TRUE;
        END IF;

        UPDATE rate_limiting.limiter_state
        SET
            water_level = v_new_water,
            last_timestamp_ms = p_timestamp_ms,
            updated_at = NOW()
        WHERE limiter_name = p_limiter_name;

    /*
     * SLIDING WINDOW
     *
     * Remove expired timestamps.
     * Accept only when the active request count
     * remains below capacity.
     */

    ELSE

        v_cutoff := p_timestamp_ms - p_window_ms;

        SELECT COALESCE(
            ARRAY_AGG(request_time ORDER BY request_time),
            ARRAY[]::BIGINT[]
        )
        INTO v_new_requests
        FROM UNNEST(v_state.request_times) AS request_time
        WHERE request_time > v_cutoff;

        v_request_count := COALESCE(
            CARDINALITY(v_new_requests),
            0
        );

        IF v_request_count < p_capacity THEN
            v_new_requests := ARRAY_APPEND(
                v_new_requests,
                p_timestamp_ms
            );

            v_accepted := TRUE;
        END IF;

        UPDATE rate_limiting.limiter_state
        SET
            request_times = v_new_requests,
            last_timestamp_ms = p_timestamp_ms,
            updated_at = NOW()
        WHERE limiter_name = p_limiter_name;

    END IF;

    RETURN v_accepted;

END;
$$;


/*
 * Example executions.
 *
 * Each limiter name has independent state.
 */

SELECT rate_limiting.check_request(
    'api-token',
    'token',
    5,
    10000,
    2,
    1000
) AS accepted;

SELECT rate_limiting.check_request(
    'api-leaky',
    'leaky',
    5,
    10000,
    2,
    1000
) AS accepted;

SELECT rate_limiting.check_request(
    'api-sliding',
    'sliding',
    5,
    10000,
    2,
    1000
) AS accepted;


/*
 * Inspect limiter states.
 */

SELECT
    limiter_name,
    algorithm,
    capacity,
    window_ms,
    refill_rate,
    tokens,
    water_level,
    last_timestamp_ms,
    CARDINALITY(request_times) AS active_requests,
    updated_at
FROM rate_limiting.limiter_state
ORDER BY limiter_name;


/*
 * Operational maintenance.
 *
 * Delete a limiter state to reset its configuration
 * and initialize it again on its next request.
 */

-- DELETE FROM rate_limiting.limiter_state
-- WHERE limiter_name = 'api-token';
