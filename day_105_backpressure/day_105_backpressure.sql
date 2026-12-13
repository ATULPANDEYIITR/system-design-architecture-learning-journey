-- ============================================================
-- BACKPRESSURE: CONTROLLING OVERLOADED SYSTEMS
-- PostgreSQL 14+
--
-- Implements bounded queue admission, workload processing,
-- rejection accounting, and overload monitoring.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. Configuration
-- ------------------------------------------------------------

CREATE TEMP TABLE bp_config (
    arrivals_per_tick BIGINT NOT NULL
        CHECK (arrivals_per_tick >= 0),

    service_rate BIGINT NOT NULL
        CHECK (service_rate >= 0),

    queue_capacity BIGINT NOT NULL
        CHECK (queue_capacity > 0),

    total_ticks INTEGER NOT NULL
        CHECK (total_ticks > 0)
) ON COMMIT DROP;

INSERT INTO bp_config VALUES (15, 10, 20, 10);


-- ------------------------------------------------------------
-- 2. Simulation results
-- ------------------------------------------------------------

CREATE TEMP TABLE bp_tick_results (
    tick_number INTEGER PRIMARY KEY,
    incoming BIGINT NOT NULL,
    accepted BIGINT NOT NULL,
    processed BIGINT NOT NULL,
    rejected BIGINT NOT NULL,
    queue_size BIGINT NOT NULL,

    CHECK (incoming = accepted + rejected),
    CHECK (queue_size >= 0)
) ON COMMIT DROP;


-- ------------------------------------------------------------
-- 3. Simulation state
-- ------------------------------------------------------------

CREATE TEMP TABLE bp_final_metrics (
    total_accepted BIGINT NOT NULL,
    total_processed BIGINT NOT NULL,
    total_rejected BIGINT NOT NULL,
    peak_queue BIGINT NOT NULL,
    remaining_work BIGINT NOT NULL
) ON COMMIT DROP;


-- ------------------------------------------------------------
-- 4. Backpressure simulation
-- ------------------------------------------------------------

DO $$
DECLARE
    v_config bp_config%ROWTYPE;

    v_queue BIGINT := 0;
    v_available BIGINT;
    v_accepted BIGINT;
    v_processed BIGINT;
    v_rejected BIGINT;

    v_total_accepted BIGINT := 0;
    v_total_processed BIGINT := 0;
    v_total_rejected BIGINT := 0;
    v_peak_queue BIGINT := 0;

    v_tick INTEGER;
BEGIN
    SELECT *
    INTO STRICT v_config
    FROM bp_config;

    FOR v_tick IN 1..v_config.total_ticks LOOP

        -- Calculate available queue capacity.
        v_available :=
            v_config.queue_capacity - v_queue;

        -- Admit only work that fits.
        v_accepted := LEAST(
            v_config.arrivals_per_tick,
            v_available
        );

        -- Reject excess incoming work.
        v_rejected :=
            v_config.arrivals_per_tick - v_accepted;

        -- Update queue after admission.
        v_queue := v_queue + v_accepted;

        -- Record the highest queue occupancy.
        v_peak_queue := GREATEST(
            v_peak_queue,
            v_queue
        );

        -- Process workload within service capacity.
        v_processed := LEAST(
            v_queue,
            v_config.service_rate
        );

        v_queue := v_queue - v_processed;

        -- Update aggregate metrics.
        v_total_accepted :=
            v_total_accepted + v_accepted;

        v_total_processed :=
            v_total_processed + v_processed;

        v_total_rejected :=
            v_total_rejected + v_rejected;

        -- Store individual tick metrics.
        INSERT INTO bp_tick_results (
            tick_number,
            incoming,
            accepted,
            processed,
            rejected,
            queue_size
        )
        VALUES (
            v_tick,
            v_config.arrivals_per_tick,
            v_accepted,
            v_processed,
            v_rejected,
            v_queue
        );

    END LOOP;

    -- Save final metrics.
    INSERT INTO bp_final_metrics (
        total_accepted,
        total_processed,
        total_rejected,
        peak_queue,
        remaining_work
    )
    VALUES (
        v_total_accepted,
        v_total_processed,
        v_total_rejected,
        v_peak_queue,
        v_queue
    );

END;
$$;


-- ------------------------------------------------------------
-- 5. Tick-by-tick execution report
-- ------------------------------------------------------------

SELECT
    tick_number,
    incoming,
    accepted,
    processed,
    rejected,
    queue_size
FROM bp_tick_results
ORDER BY tick_number;


-- ------------------------------------------------------------
-- 6. Aggregate performance report
-- ------------------------------------------------------------

SELECT
    total_accepted,
    total_processed,
    total_rejected,
    peak_queue,
    remaining_work,

    CASE
        WHEN total_accepted + total_rejected = 0
        THEN 0::NUMERIC

        ELSE ROUND(
            total_rejected::NUMERIC
            /
            (total_accepted + total_rejected)
            * 100,
            2
        )
    END AS rejection_rate_percent,

    CASE
        WHEN total_rejected > 0
            THEN 'OVERLOADED'

        WHEN remaining_work > 0
            THEN 'QUEUE PENDING'

        ELSE 'STABLE'
    END AS system_status

FROM bp_final_metrics;


COMMIT;
