/*
============================================================
HORIZONTAL AUTO SCALING AND ELASTICITY
PostgreSQL 15+

Features:
1. Horizontal scaling decisions.
2. CPU-based capacity estimation.
3. Queue-depth-based capacity estimation.
4. Scale-out and scale-in hysteresis.
5. Minimum and maximum replica enforcement.
6. Scaling step restrictions.
7. Scale-in cooldown enforcement.
8. Persistent scaling decision history.
============================================================
*/

CREATE SCHEMA IF NOT EXISTS autoscaling;

-- Remove previous objects in dependency order.
DROP VIEW IF EXISTS autoscaling.scaling_history_summary;
DROP FUNCTION IF EXISTS autoscaling.evaluate_scaling(
    INTEGER, NUMERIC, BIGINT, INTEGER, INTEGER, INTEGER, BOOLEAN
);
DROP TABLE IF EXISTS autoscaling.scaling_history;

-- Persistent record of scaling decisions.
CREATE TABLE autoscaling.scaling_history (
    decision_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    current_replicas INTEGER NOT NULL,
    desired_replicas INTEGER NOT NULL,

    cpu_percent NUMERIC(6,2) NOT NULL,
    queue_depth BIGINT NOT NULL,

    min_replicas INTEGER NOT NULL,
    max_replicas INTEGER NOT NULL,
    max_step INTEGER NOT NULL,

    action VARCHAR(12) NOT NULL,
    reason TEXT NOT NULL,

    cooldown_elapsed BOOLEAN NOT NULL,

    projected_cpu NUMERIC(8,2) NOT NULL,

    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_current_replicas
        CHECK (current_replicas >= min_replicas
               AND current_replicas <= max_replicas),

    CONSTRAINT valid_desired_replicas
        CHECK (desired_replicas >= min_replicas
               AND desired_replicas <= max_replicas),

    CONSTRAINT valid_cpu
        CHECK (cpu_percent BETWEEN 0 AND 100),

    CONSTRAINT valid_queue
        CHECK (queue_depth >= 0),

    CONSTRAINT valid_limits
        CHECK (min_replicas >= 1
               AND max_replicas >= min_replicas
               AND max_step >= 1),

    CONSTRAINT valid_action
        CHECK (action IN ('SCALE_OUT', 'SCALE_IN', 'HOLD'))
);

CREATE INDEX idx_scaling_history_evaluated_at
ON autoscaling.scaling_history (evaluated_at DESC);

CREATE INDEX idx_scaling_history_action
ON autoscaling.scaling_history (action, evaluated_at DESC);


-- Evaluate one autoscaling decision.
CREATE OR REPLACE FUNCTION autoscaling.evaluate_scaling(
    p_current_replicas INTEGER,
    p_cpu_percent NUMERIC,
    p_queue_depth BIGINT,
    p_min_replicas INTEGER DEFAULT 2,
    p_max_replicas INTEGER DEFAULT 20,
    p_max_step INTEGER DEFAULT 3,
    p_cooldown_elapsed BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    current_replicas INTEGER,
    desired_replicas INTEGER,
    scaling_action TEXT,
    scaling_reason TEXT,
    projected_cpu NUMERIC
)
LANGUAGE plpgsql
AS $function$
DECLARE
    v_cpu_required INTEGER;
    v_queue_required BIGINT;
    v_required BIGINT;

    v_scale_out BOOLEAN;
    v_scale_in BOOLEAN;

    v_desired INTEGER;
    v_action TEXT;
    v_reason TEXT;
    v_projected_cpu NUMERIC;
BEGIN

    -- Validate required inputs.
    IF p_current_replicas IS NULL
       OR p_cpu_percent IS NULL
       OR p_queue_depth IS NULL
       OR p_min_replicas IS NULL
       OR p_max_replicas IS NULL
       OR p_max_step IS NULL
       OR p_cooldown_elapsed IS NULL THEN

        RAISE EXCEPTION 'All input parameters must be non-null.';
    END IF;

    IF p_min_replicas < 1 THEN
        RAISE EXCEPTION 'Minimum replicas must be at least 1.';
    END IF;

    IF p_max_replicas < p_min_replicas THEN
        RAISE EXCEPTION 'Maximum replicas cannot be below minimum.';
    END IF;

    IF p_current_replicas < p_min_replicas
       OR p_current_replicas > p_max_replicas THEN

        RAISE EXCEPTION
            'Current replicas must be between % and %.',
            p_min_replicas,
            p_max_replicas;
    END IF;

    IF p_cpu_percent < 0 OR p_cpu_percent > 100 THEN
        RAISE EXCEPTION 'CPU utilization must be between 0 and 100.';
    END IF;

    IF p_queue_depth < 0 THEN
        RAISE EXCEPTION 'Queue depth cannot be negative.';
    END IF;

    IF p_max_step < 1 THEN
        RAISE EXCEPTION 'Maximum scaling step must be at least 1.';
    END IF;

    -- Calculate required capacity using CPU utilization.
    v_cpu_required := CEIL(
        p_current_replicas * p_cpu_percent / 70.0
    )::INTEGER;

    -- Calculate required capacity using queue depth.
    v_queue_required := CEIL(
        p_queue_depth::NUMERIC / 20.0
    )::BIGINT;

    -- Select the larger capacity requirement.
    v_required := GREATEST(
        p_min_replicas,
        v_cpu_required,
        v_queue_required
    );

    v_required := LEAST(v_required, p_max_replicas);

    -- Scaling hysteresis prevents unnecessary fluctuations.
    v_scale_out :=
        p_cpu_percent >= 75
        OR p_queue_depth >
           p_current_replicas::BIGINT * 20;

    v_scale_in :=
        p_cpu_percent <= 30
        AND p_queue_depth <
            p_current_replicas::BIGINT * 10;

    v_desired := p_current_replicas;

    v_action := 'HOLD';

    v_reason :=
        'Workload is within the scaling hysteresis range.';

    -- Scale out.
    IF v_scale_out
       AND p_current_replicas < p_max_replicas THEN

        v_desired := LEAST(
            v_required,
            p_current_replicas + p_max_step,
            p_max_replicas
        );

        IF v_desired > p_current_replicas THEN
            v_action := 'SCALE_OUT';
            v_reason :=
                'High CPU utilization or excessive queue depth.';
        ELSE
            v_reason := 'Calculated demand is already satisfied.';
        END IF;

    -- Scale in after cooldown.
    ELSIF v_scale_in AND p_cooldown_elapsed THEN

        v_desired := GREATEST(
            v_required,
            p_current_replicas - p_max_step,
            p_min_replicas
        );

        IF v_desired < p_current_replicas THEN
            v_action := 'SCALE_IN';
            v_reason :=
                'Low CPU utilization and low queue depth.';
        ELSE
            v_reason :=
                'Minimum capacity or calculated demand reached.';
        END IF;

    ELSIF v_scale_in AND NOT p_cooldown_elapsed THEN

        v_reason := 'Scale-in cooldown period has not elapsed.';

    ELSIF v_scale_out THEN

        v_reason := 'Maximum replica capacity reached.';

    END IF;

    -- Estimate CPU utilization after applying the decision.
    v_projected_cpu := ROUND(
        p_cpu_percent * p_current_replicas / v_desired,
        2
    );

    -- Save the decision for monitoring and auditing.
    INSERT INTO autoscaling.scaling_history (
        current_replicas,
        desired_replicas,
        cpu_percent,
        queue_depth,
        min_replicas,
        max_replicas,
        max_step,
        action,
        reason,
        cooldown_elapsed,
        projected_cpu
    )
    VALUES (
        p_current_replicas,
        v_desired,
        p_cpu_percent,
        p_queue_depth,
        p_min_replicas,
        p_max_replicas,
        p_max_step,
        v_action,
        v_reason,
        p_cooldown_elapsed,
        v_projected_cpu
    );

    RETURN QUERY
    SELECT
        p_current_replicas,
        v_desired,
        v_action,
        v_reason,
        v_projected_cpu;

END;
$function$;


-- Historical scaling decision summary.
CREATE OR REPLACE VIEW autoscaling.scaling_history_summary AS
SELECT
    action,
    COUNT(*) AS total_decisions,
    AVG(cpu_percent) AS average_cpu_percent,
    AVG(queue_depth) AS average_queue_depth,
    AVG(desired_replicas) AS average_desired_replicas,
    MAX(evaluated_at) AS last_evaluated_at
FROM autoscaling.scaling_history
GROUP BY action;


-- ==========================================================
-- EXECUTION EXAMPLES
-- ==========================================================

-- Example 1: High workload. Scale out.
SELECT *
FROM autoscaling.evaluate_scaling(
    4,       -- Current replicas
    90,      -- CPU percentage
    120,     -- Queue depth
    2,       -- Minimum replicas
    20,      -- Maximum replicas
    3,       -- Maximum change per evaluation
    FALSE    -- Scale-in cooldown elapsed
);

-- Example 2: Low workload. Scale in.
SELECT *
FROM autoscaling.evaluate_scaling(
    8,
    15,
    10,
    2,
    20,
    3,
    TRUE
);

-- Example 3: Low workload but cooldown is active.
SELECT *
FROM autoscaling.evaluate_scaling(
    8,
    15,
    10,
    2,
    20,
    3,
    FALSE
);

-- Example 4: Moderate workload. Hold capacity.
SELECT *
FROM autoscaling.evaluate_scaling(
    4,
    55,
    50,
    2,
    20,
    3,
    TRUE
);

-- Example 5: Inspect scaling history.
SELECT *
FROM autoscaling.scaling_history
ORDER BY evaluated_at DESC;

-- Example 6: Review scaling action statistics.
SELECT *
FROM autoscaling.scaling_history_summary;
