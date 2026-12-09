-- ============================================================
-- KUBERNETES RELATIONAL WORKLOAD MANAGEMENT MODEL
-- PostgreSQL 14+
--
-- Models:
--   Clusters
--   Nodes
--   Namespaces
--   Container specifications
--   Pods
--   Deployments
--   Replica management
--   Services and endpoint discovery
--   Rolling deployment revisions
--   Resource allocation
--   Scaling decisions
--   Autoscaling metrics
--   Workload events
--   Availability reporting
--
-- This database represents a control-plane learning model.
-- It does not replace the Kubernetes API server or scheduler.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS kube;
SET search_path TO kube, public;

-- ============================================================
-- 1. DOMAIN TYPES
-- ============================================================

CREATE TYPE pod_phase AS ENUM (
    'Pending',
    'Running',
    'Succeeded',
    'Failed',
    'Unknown'
);

CREATE TYPE deployment_strategy AS ENUM (
    'RollingUpdate',
    'Recreate'
);

CREATE TYPE service_type AS ENUM (
    'ClusterIP',
    'NodePort',
    'LoadBalancer'
);

CREATE TYPE scaling_source AS ENUM (
    'Manual',
    'HorizontalPodAutoscaler',
    'Controller'
);

CREATE TYPE workload_event_type AS ENUM (
    'POD_CREATED',
    'POD_SCHEDULED',
    'POD_FAILED',
    'POD_DELETED',
    'DEPLOYMENT_CREATED',
    'DEPLOYMENT_SCALED',
    'DEPLOYMENT_UPDATED',
    'DEPLOYMENT_ROLLED_BACK',
    'SERVICE_CREATED',
    'SCALING_REJECTED'
);

-- ============================================================
-- 2. CLUSTER AND INFRASTRUCTURE
-- ============================================================

CREATE TABLE clusters (
    cluster_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_name VARCHAR(100) NOT NULL UNIQUE,
    environment VARCHAR(30) NOT NULL,
    region VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_cluster_name
        CHECK (length(trim(cluster_name)) > 0)
);

CREATE TABLE namespaces (
    namespace_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id),
    namespace_name VARCHAR(63) NOT NULL,
    environment VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (cluster_id, namespace_name)
);

CREATE TABLE nodes (
    node_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id),
    node_name VARCHAR(100) NOT NULL,
    cpu_capacity NUMERIC(10,3) NOT NULL,
    memory_capacity_mib INTEGER NOT NULL,
    cpu_allocated NUMERIC(10,3) NOT NULL DEFAULT 0,
    memory_allocated_mib INTEGER NOT NULL DEFAULT 0,
    schedulable BOOLEAN NOT NULL DEFAULT TRUE,
    node_labels JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (cluster_id, node_name),

    CHECK (cpu_capacity > 0),
    CHECK (memory_capacity_mib > 0),
    CHECK (cpu_allocated >= 0),
    CHECK (memory_allocated_mib >= 0),
    CHECK (cpu_allocated <= cpu_capacity),
    CHECK (memory_allocated_mib <= memory_capacity_mib),
    CHECK (jsonb_typeof(node_labels) = 'object')
);

CREATE INDEX idx_nodes_cluster_schedulable
ON nodes(cluster_id, schedulable);

-- ============================================================
-- 3. CONTAINER SPECIFICATIONS
-- ============================================================

CREATE TABLE container_specs (
    container_spec_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    namespace_id BIGINT NOT NULL REFERENCES namespaces(namespace_id),
    container_name VARCHAR(100) NOT NULL,
    image VARCHAR(512) NOT NULL,
    cpu_request NUMERIC(10,3) NOT NULL,
    cpu_limit NUMERIC(10,3) NOT NULL,
    memory_request_mib INTEGER NOT NULL,
    memory_limit_mib INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (length(trim(container_name)) > 0),
    CHECK (length(trim(image)) > 0),
    CHECK (cpu_request > 0),
    CHECK (cpu_limit >= cpu_request),
    CHECK (memory_request_mib > 0),
    CHECK (memory_limit_mib >= memory_request_mib)
);

CREATE INDEX idx_container_specs_namespace
ON container_specs(namespace_id);

-- ============================================================
-- 4. DEPLOYMENTS AND PODS
-- ============================================================

CREATE TABLE deployments (
    deployment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    namespace_id BIGINT NOT NULL REFERENCES namespaces(namespace_id),
    deployment_name VARCHAR(100) NOT NULL,
    container_spec_id BIGINT NOT NULL
        REFERENCES container_specs(container_spec_id),

    desired_replicas INTEGER NOT NULL DEFAULT 1,
    max_surge INTEGER NOT NULL DEFAULT 1,
    max_unavailable INTEGER NOT NULL DEFAULT 0,

    strategy deployment_strategy NOT NULL DEFAULT 'RollingUpdate',

    revision INTEGER NOT NULL DEFAULT 1,
    paused BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (namespace_id, deployment_name),

    CHECK (desired_replicas >= 0),
    CHECK (max_surge >= 0),
    CHECK (max_unavailable >= 0),
    CHECK (revision >= 1),
    CHECK (
        strategy <> 'RollingUpdate'
        OR max_surge > 0
        OR max_unavailable > 0
    )
);

CREATE INDEX idx_deployments_namespace
ON deployments(namespace_id);

CREATE TABLE deployment_labels (
    deployment_id BIGINT NOT NULL
        REFERENCES deployments(deployment_id) ON DELETE CASCADE,
    label_key VARCHAR(63) NOT NULL,
    label_value VARCHAR(253) NOT NULL,

    PRIMARY KEY (deployment_id, label_key)
);

CREATE TABLE deployment_selectors (
    deployment_id BIGINT NOT NULL
        REFERENCES deployments(deployment_id) ON DELETE CASCADE,
    label_key VARCHAR(63) NOT NULL,
    label_value VARCHAR(253) NOT NULL,

    PRIMARY KEY (deployment_id, label_key)
);

CREATE TABLE pods (
    pod_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    deployment_id BIGINT NOT NULL
        REFERENCES deployments(deployment_id),
    namespace_id BIGINT NOT NULL
        REFERENCES namespaces(namespace_id),
    node_id BIGINT REFERENCES nodes(node_id),
    container_spec_id BIGINT NOT NULL
        REFERENCES container_specs(container_spec_id),

    pod_name VARCHAR(150) NOT NULL UNIQUE,
    phase pod_phase NOT NULL DEFAULT 'Pending',
    ready BOOLEAN NOT NULL DEFAULT FALSE,

    revision INTEGER NOT NULL DEFAULT 1,
    restart_count INTEGER NOT NULL DEFAULT 0,

    cpu_allocated NUMERIC(10,3) NOT NULL,
    memory_allocated_mib INTEGER NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    started_at TIMESTAMPTZ,
    terminated_at TIMESTAMPTZ,

    CHECK (revision >= 1),
    CHECK (restart_count >= 0),
    CHECK (cpu_allocated > 0),
    CHECK (memory_allocated_mib > 0),

    CHECK (
        (phase = 'Running' AND node_id IS NOT NULL)
        OR
        (phase <> 'Running' AND ready = FALSE)
    )
);

CREATE INDEX idx_pods_deployment_phase
ON pods(deployment_id, phase);

CREATE INDEX idx_pods_namespace_ready
ON pods(namespace_id, ready)
WHERE ready = TRUE;

CREATE INDEX idx_pods_node
ON pods(node_id)
WHERE node_id IS NOT NULL;

CREATE TABLE pod_labels (
    pod_id BIGINT NOT NULL REFERENCES pods(pod_id) ON DELETE CASCADE,
    label_key VARCHAR(63) NOT NULL,
    label_value VARCHAR(253) NOT NULL,

    PRIMARY KEY (pod_id, label_key)
);

-- ============================================================
-- 5. SERVICES AND PORT MAPPING
-- ============================================================

CREATE TABLE services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    namespace_id BIGINT NOT NULL REFERENCES namespaces(namespace_id),
    service_name VARCHAR(100) NOT NULL,
    service_kind service_type NOT NULL DEFAULT 'ClusterIP',
    service_port INTEGER NOT NULL,
    target_port INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (namespace_id, service_name),

    CHECK (service_port BETWEEN 1 AND 65535),
    CHECK (target_port BETWEEN 1 AND 65535)
);

CREATE TABLE service_selectors (
    service_id BIGINT NOT NULL
        REFERENCES services(service_id) ON DELETE CASCADE,
    label_key VARCHAR(63) NOT NULL,
    label_value VARCHAR(253) NOT NULL,

    PRIMARY KEY (service_id, label_key)
);

CREATE INDEX idx_service_namespace
ON services(namespace_id);

-- ============================================================
-- 6. DEPLOYMENT REVISION HISTORY
-- ============================================================

CREATE TABLE deployment_revisions (
    revision_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    deployment_id BIGINT NOT NULL
        REFERENCES deployments(deployment_id),
    revision_number INTEGER NOT NULL,
    container_spec_id BIGINT NOT NULL
        REFERENCES container_specs(container_spec_id),
    change_description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (deployment_id, revision_number),
    CHECK (revision_number >= 1)
);

CREATE INDEX idx_revision_history
ON deployment_revisions(deployment_id, revision_number DESC);

-- ============================================================
-- 7. SCALING DECISIONS AND METRICS
-- ============================================================

CREATE TABLE scaling_decisions (
    scaling_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    deployment_id BIGINT NOT NULL
        REFERENCES deployments(deployment_id),
    scaling_method scaling_source NOT NULL,
    observed_cpu_percent NUMERIC(7,2),
    target_cpu_percent NUMERIC(7,2),
    previous_replicas INTEGER NOT NULL,
    desired_replicas INTEGER NOT NULL,
    decision_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (
        observed_cpu_percent IS NULL
        OR observed_cpu_percent >= 0
    ),
    CHECK (
        target_cpu_percent IS NULL
        OR target_cpu_percent > 0
    ),
    CHECK (previous_replicas >= 0),
    CHECK (desired_replicas >= 0)
);

CREATE TABLE pod_metrics (
    metric_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    pod_id BIGINT NOT NULL REFERENCES pods(pod_id),
    cpu_usage_millicores INTEGER NOT NULL,
    memory_usage_mib INTEGER NOT NULL,
    sampled_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (cpu_usage_millicores >= 0),
    CHECK (memory_usage_mib >= 0)
);

CREATE INDEX idx_pod_metrics_time
ON pod_metrics(pod_id, sampled_at DESC);

-- ============================================================
-- 8. WORKLOAD EVENTS
-- ============================================================

CREATE TABLE workload_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cluster_id BIGINT NOT NULL REFERENCES clusters(cluster_id),
    deployment_id BIGINT REFERENCES deployments(deployment_id),
    pod_id BIGINT REFERENCES pods(pod_id),
    event_type workload_event_type NOT NULL,
    message TEXT NOT NULL,
    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (jsonb_typeof(event_details) = 'object')
);

CREATE INDEX idx_workload_events_time
ON workload_events(cluster_id, created_at DESC);

CREATE INDEX idx_workload_events_deployment
ON workload_events(deployment_id, created_at DESC);

-- ============================================================
-- 9. RESOURCE ALLOCATION TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION validate_pod_allocation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_namespace BIGINT;
    v_cluster BIGINT;
    v_cpu_request NUMERIC(10,3);
    v_memory_request INTEGER;
BEGIN
    SELECT
        namespace_id,
        cpu_request,
        memory_request_mib
    INTO
        v_namespace,
        v_cpu_request,
        v_memory_request
    FROM container_specs
    WHERE container_spec_id = NEW.container_spec_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Container specification not found';
    END IF;

    IF NEW.namespace_id <> v_namespace THEN
        RAISE EXCEPTION
            'Pod and container specification namespaces differ';
    END IF;

    IF NEW.cpu_allocated <> v_cpu_request
       OR NEW.memory_allocated_mib <> v_memory_request THEN
        RAISE EXCEPTION
            'Pod resource allocation differs from container request';
    END IF;

    IF NEW.phase = 'Running' THEN
        SELECT cluster_id
        INTO v_cluster
        FROM namespaces
        WHERE namespace_id = NEW.namespace_id;

        PERFORM 1
        FROM nodes
        WHERE node_id = NEW.node_id
          AND cluster_id = v_cluster
          AND schedulable = TRUE
          AND cpu_allocated + NEW.cpu_allocated <= cpu_capacity
          AND memory_allocated_mib + NEW.memory_allocated_mib
              <= memory_capacity_mib
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION
                'Node unavailable or insufficient resources';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_pod_allocation
BEFORE INSERT OR UPDATE OF
    node_id,
    namespace_id,
    container_spec_id,
    phase,
    cpu_allocated,
    memory_allocated_mib
ON pods
FOR EACH ROW
EXECUTE FUNCTION validate_pod_allocation();

-- ============================================================
-- 10. NODE RESOURCE ACCOUNTING
-- ============================================================

CREATE OR REPLACE FUNCTION maintain_node_allocation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.phase = 'Running' THEN
            UPDATE nodes
            SET
                cpu_allocated = cpu_allocated + NEW.cpu_allocated,
                memory_allocated_mib =
                    memory_allocated_mib + NEW.memory_allocated_mib
            WHERE node_id = NEW.node_id;
        END IF;

        RETURN NEW;
    END IF;

    IF TG_OP = 'DELETE' THEN
        IF OLD.phase = 'Running' THEN
            UPDATE nodes
            SET
                cpu_allocated = cpu_allocated - OLD.cpu_allocated,
                memory_allocated_mib =
                    memory_allocated_mib - OLD.memory_allocated_mib
            WHERE node_id = OLD.node_id;
        END IF;

        RETURN OLD;
    END IF;

    IF OLD.phase = 'Running' THEN
        UPDATE nodes
        SET
            cpu_allocated = cpu_allocated - OLD.cpu_allocated,
            memory_allocated_mib =
                memory_allocated_mib - OLD.memory_allocated_mib
        WHERE node_id = OLD.node_id;
    END IF;

    IF NEW.phase = 'Running' THEN
        UPDATE nodes
        SET
            cpu_allocated = cpu_allocated + NEW.cpu_allocated,
            memory_allocated_mib =
                memory_allocated_mib + NEW.memory_allocated_mib
        WHERE node_id = NEW.node_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_maintain_node_allocation
AFTER INSERT OR UPDATE OF
    node_id,
    phase,
    cpu_allocated,
    memory_allocated_mib
OR DELETE
ON pods
FOR EACH ROW
EXECUTE FUNCTION maintain_node_allocation();

-- ============================================================
-- 11. DEPLOYMENT STATUS VIEW
-- ============================================================

CREATE OR REPLACE VIEW deployment_status AS
SELECT
    d.deployment_id,
    n.namespace_name,
    d.deployment_name,
    d.desired_replicas,
    COUNT(p.pod_id) AS current_replicas,

    COUNT(p.pod_id) FILTER (
        WHERE p.phase = 'Running'
    ) AS running_replicas,

    COUNT(p.pod_id) FILTER (
        WHERE p.ready = TRUE
          AND p.phase = 'Running'
    ) AS ready_replicas,

    d.desired_replicas -
        COUNT(p.pod_id) FILTER (
            WHERE p.ready = TRUE
              AND p.phase = 'Running'
        ) AS unavailable_replicas,

    COUNT(p.pod_id) FILTER (
        WHERE p.phase = 'Failed'
    ) AS failed_replicas,

    d.revision,
    d.strategy

FROM deployments d
JOIN namespaces n
    ON n.namespace_id = d.namespace_id
LEFT JOIN pods p
    ON p.deployment_id = d.deployment_id
GROUP BY
    d.deployment_id,
    n.namespace_name,
    d.deployment_name,
    d.desired_replicas,
    d.revision,
    d.strategy;

-- ============================================================
-- 12. SERVICE ENDPOINT DISCOVERY VIEW
-- ============================================================

CREATE OR REPLACE VIEW service_endpoints AS
SELECT
    s.service_id,
    s.service_name,
    n.namespace_name,
    p.pod_id,
    p.pod_name,
    p.node_id,
    s.service_port,
    s.target_port

FROM services s
JOIN namespaces n
    ON n.namespace_id = s.namespace_id
JOIN service_selectors ss
    ON ss.service_id = s.service_id
JOIN pods p
    ON p.namespace_id = s.namespace_id
   AND p.ready = TRUE
   AND p.phase = 'Running'
JOIN pod_labels pl
    ON pl.pod_id = p.pod_id
   AND pl.label_key = ss.label_key
   AND pl.label_value = ss.label_value

GROUP BY
    s.service_id,
    s.service_name,
    n.namespace_name,
    p.pod_id,
    p.pod_name,
    p.node_id,
    s.service_port,
    s.target_port

HAVING COUNT(*) = (
    SELECT COUNT(*)
    FROM service_selectors
    WHERE service_id = s.service_id
);

-- ============================================================
-- 13. DEPLOYMENT CREATION PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE create_deployment(
    p_namespace_id BIGINT,
    p_name VARCHAR(100),
    p_container_spec_id BIGINT,
    p_replicas INTEGER,
    p_max_surge INTEGER DEFAULT 1,
    p_max_unavailable INTEGER DEFAULT 0
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_deployment_id BIGINT;
    v_cluster_id BIGINT;
BEGIN
    IF p_replicas < 0
       OR p_max_surge < 0
       OR p_max_unavailable < 0 THEN
        RAISE EXCEPTION 'Invalid deployment replica configuration';
    END IF;

    PERFORM 1
    FROM namespaces
    WHERE namespace_id = p_namespace_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Namespace not found';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM container_specs
        WHERE container_spec_id = p_container_spec_id
          AND namespace_id = p_namespace_id
    ) THEN
        RAISE EXCEPTION
            'Container specification does not belong to namespace';
    END IF;

    INSERT INTO deployments (
        namespace_id,
        deployment_name,
        container_spec_id,
        desired_replicas,
        max_surge,
        max_unavailable
    )
    VALUES (
        p_namespace_id,
        p_name,
        p_container_spec_id,
        p_replicas,
        p_max_surge,
        p_max_unavailable
    )
    RETURNING deployment_id INTO v_deployment_id;

    SELECT cluster_id
    INTO v_cluster_id
    FROM namespaces
    WHERE namespace_id = p_namespace_id;

    INSERT INTO deployment_revisions (
        deployment_id,
        revision_number,
        container_spec_id,
        change_description
    )
    VALUES (
        v_deployment_id,
        1,
        p_container_spec_id,
        'Initial deployment'
    );

    INSERT INTO workload_events (
        cluster_id,
        deployment_id,
        event_type,
        message
    )
    VALUES (
        v_cluster_id,
        v_deployment_id,
        'DEPLOYMENT_CREATED',
        'Deployment created'
    );
END;
$$;

-- ============================================================
-- 14. SCALING PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE scale_deployment(
    p_deployment_id BIGINT,
    p_desired_replicas INTEGER,
    p_source scaling_source DEFAULT 'Manual'
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_previous INTEGER;
    v_cluster_id BIGINT;
BEGIN
    IF p_desired_replicas < 0 THEN
        RAISE EXCEPTION 'Replica count cannot be negative';
    END IF;

    SELECT
        d.desired_replicas,
        n.cluster_id
    INTO
        v_previous,
        v_cluster_id
    FROM deployments d
    JOIN namespaces n
        ON n.namespace_id = d.namespace_id
    WHERE d.deployment_id = p_deployment_id
    FOR UPDATE OF d;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Deployment not found';
    END IF;

    UPDATE deployments
    SET
        desired_replicas = p_desired_replicas,
        updated_at = CURRENT_TIMESTAMP
    WHERE deployment_id = p_deployment_id;

    INSERT INTO scaling_decisions (
        deployment_id,
        scaling_method,
        previous_replicas,
        desired_replicas,
        decision_reason
    )
    VALUES (
        p_deployment_id,
        p_source,
        v_previous,
        p_desired_replicas,
        'Replica count changed through scaling procedure'
    );

    INSERT INTO workload_events (
        cluster_id,
        deployment_id,
        event_type,
        message,
        event_details
    )
    VALUES (
        v_cluster_id,
        p_deployment_id,
        'DEPLOYMENT_SCALED',
        'Desired replica count updated',
        jsonb_build_object(
            'previous', v_previous,
            'desired', p_desired_replicas,
            'source', p_source
        )
    );
END;
$$;

-- ============================================================
-- 15. AUTOSCALING FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION calculate_desired_replicas(
    p_current INTEGER,
    p_observed_cpu NUMERIC,
    p_target_cpu NUMERIC,
    p_minimum INTEGER,
    p_maximum INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_desired INTEGER;
BEGIN
    IF p_current < 0
       OR p_observed_cpu < 0
       OR p_target_cpu <= 0
       OR p_minimum < 0
       OR p_maximum < p_minimum THEN
        RAISE EXCEPTION 'Invalid autoscaling input';
    END IF;

    v_desired := CEIL(
        p_current * p_observed_cpu / p_target_cpu
    );

    RETURN GREATEST(
        p_minimum,
        LEAST(p_maximum, v_desired)
    );
END;
$$;

-- ============================================================
-- 16. SAMPLE CLUSTER
-- ============================================================

INSERT INTO clusters (
    cluster_name,
    environment,
    region
)
VALUES (
    'production-cluster',
    'production',
    'ap-south-1'
);

INSERT INTO namespaces (
    cluster_id,
    namespace_name,
    environment
)
SELECT
    cluster_id,
    'production',
    'production'
FROM clusters
WHERE cluster_name = 'production-cluster';

INSERT INTO nodes (
    cluster_id,
    node_name,
    cpu_capacity,
    memory_capacity_mib,
    node_labels
)
SELECT
    cluster_id,
    'worker-1',
    8.0,
    8192,
    '{"role":"worker","zone":"zone-a"}'::JSONB
FROM clusters
WHERE cluster_name = 'production-cluster';

INSERT INTO nodes (
    cluster_id,
    node_name,
    cpu_capacity,
    memory_capacity_mib,
    node_labels
)
SELECT
    cluster_id,
    'worker-2',
    8.0,
    8192,
    '{"role":"worker","zone":"zone-b"}'::JSONB
FROM clusters
WHERE cluster_name = 'production-cluster';

INSERT INTO container_specs (
    namespace_id,
    container_name,
    image,
    cpu_request,
    cpu_limit,
    memory_request_mib,
    memory_limit_mib
)
SELECT
    namespace_id,
    'inventory-api',
    'registry.example.com/inventory:1.0',
    0.5,
    1.0,
    256,
    512
FROM namespaces
WHERE namespace_name = 'production';

INSERT INTO container_specs (
    namespace_id,
    container_name,
    image,
    cpu_request,
    cpu_limit,
    memory_request_mib,
    memory_limit_mib
)
SELECT
    namespace_id,
    'inventory-api',
    'registry.example.com/inventory:2.0',
    0.5,
    1.0,
    256,
    512
FROM namespaces
WHERE namespace_name = 'production';

-- ============================================================
-- 17. CREATE INITIAL DEPLOYMENT
-- ============================================================

CALL create_deployment(
    (
        SELECT namespace_id
        FROM namespaces
        WHERE namespace_name = 'production'
    ),
    'inventory-api',
    (
        SELECT container_spec_id
        FROM container_specs
        WHERE image = 'registry.example.com/inventory:1.0'
    ),
    3,
    3,
    0
);

-- ============================================================
-- 18. ADD DEPLOYMENT LABELS AND SELECTORS
-- ============================================================

INSERT INTO deployment_labels (
    deployment_id,
    label_key,
    label_value
)
SELECT deployment_id, 'app', 'inventory-api'
FROM deployments
WHERE deployment_name = 'inventory-api';

INSERT INTO deployment_labels (
    deployment_id,
    label_key,
    label_value
)
SELECT deployment_id, 'tier', 'backend'
FROM deployments
WHERE deployment_name = 'inventory-api';

INSERT INTO deployment_selectors (
    deployment_id,
    label_key,
    label_value
)
SELECT deployment_id, 'app', 'inventory-api'
FROM deployments
WHERE deployment_name = 'inventory-api';

-- ============================================================
-- 19. CREATE RUNNING PODS
-- Resource allocation is automatically accounted for by triggers.
-- ============================================================

WITH deployment_data AS (
    SELECT
        d.deployment_id,
        d.namespace_id,
        d.container_spec_id,
        cs.cpu_request,
        cs.memory_request_mib
    FROM deployments d
    JOIN container_specs cs
        ON cs.container_spec_id = d.container_spec_id
    WHERE d.deployment_name = 'inventory-api'
),
node_data AS (
    SELECT
        node_id,
        ROW_NUMBER() OVER (ORDER BY node_name) AS node_number
    FROM nodes
    WHERE schedulable = TRUE
)
INSERT INTO pods (
    deployment_id,
    namespace_id,
    node_id,
    container_spec_id,
    pod_name,
    phase,
    ready,
    revision,
    cpu_allocated,
    memory_allocated_mib,
    started_at
)
SELECT
    d.deployment_id,
    d.namespace_id,
    n.node_id,
    d.container_spec_id,
    'inventory-api-' || g.number,
    'Running',
    TRUE,
    1,
    d.cpu_request,
    d.memory_request_mib,
    CURRENT_TIMESTAMP
FROM deployment_data d
CROSS JOIN generate_series(1, 3) AS g(number)
JOIN node_data n
    ON n.node_number = CASE
        WHEN g.number = 1 THEN 1
        WHEN g.number = 2 THEN 2
        ELSE 1
    END;

INSERT INTO pod_labels (
    pod_id,
    label_key,
    label_value
)
SELECT pod_id, 'app', 'inventory-api'
FROM pods;

INSERT INTO pod_labels (
    pod_id,
    label_key,
    label_value
)
SELECT pod_id, 'tier', 'backend'
FROM pods;

-- ============================================================
-- 20. CREATE SERVICE
-- ============================================================

INSERT INTO services (
    namespace_id,
    service_name,
    service_kind,
    service_port,
    target_port
)
SELECT
    namespace_id,
    'inventory-service',
    'ClusterIP',
    80,
    8080
FROM namespaces
WHERE namespace_name = 'production';

INSERT INTO service_selectors (
    service_id,
    label_key,
    label_value
)
SELECT service_id, 'app', 'inventory-api'
FROM services
WHERE service_name = 'inventory-service';

-- ============================================================
-- 21. ADD SAMPLE METRICS
-- ============================================================

INSERT INTO pod_metrics (
    pod_id,
    cpu_usage_millicores,
    memory_usage_mib
)
SELECT
    pod_id,
    450,
    190
FROM pods
WHERE pod_name = 'inventory-api-1';

INSERT INTO pod_metrics (
    pod_id,
    cpu_usage_millicores,
    memory_usage_mib
)
SELECT
    pod_id,
    650,
    220
FROM pods
WHERE pod_name = 'inventory-api-2';

INSERT INTO pod_metrics (
    pod_id,
    cpu_usage_millicores,
    memory_usage_mib
)
SELECT
    pod_id,
    800,
    240
FROM pods
WHERE pod_name = 'inventory-api-3';

-- ============================================================
-- 22. SAMPLE INVALID CASES
-- Run each invalid statement independently to observe rejection.
-- ============================================================

-- Invalid negative replica count:
-- CALL scale_deployment(1, -2, 'Manual');

-- Invalid autoscaling target:
-- SELECT calculate_desired_replicas(3, 80, 0, 1, 10);

-- Invalid resource request:
-- INSERT INTO container_specs (
--     namespace_id, container_name, image,
--     cpu_request, cpu_limit,
--     memory_request_mib, memory_limit_mib
-- )
-- SELECT namespace_id, 'invalid', 'invalid:1',
--        2, 1, 1024, 512
-- FROM namespaces
-- WHERE namespace_name = 'production';

-- ============================================================
-- 23. RETRIEVAL: DEPLOYMENT STATUS
-- ============================================================

SELECT *
FROM deployment_status
ORDER BY namespace_name, deployment_name;

-- ============================================================
-- 24. RETRIEVAL: POD INVENTORY
-- ============================================================

SELECT
    p.pod_name,
    p.phase,
    p.ready,
    p.revision,
    p.restart_count,
    n.node_name,
    cs.image
FROM pods p
LEFT JOIN nodes n
    ON n.node_id = p.node_id
JOIN container_specs cs
    ON cs.container_spec_id = p.container_spec_id
ORDER BY p.pod_id;

-- ============================================================
-- 25. RETRIEVAL: SERVICE ENDPOINTS
-- ============================================================

SELECT *
FROM service_endpoints
ORDER BY service_name, pod_name;

-- ============================================================
-- 26. AGGREGATION: NODE RESOURCE UTILIZATION
-- ============================================================

SELECT
    node_name,
    cpu_capacity,
    cpu_allocated,
    ROUND(
        100.0 * cpu_allocated / cpu_capacity,
        2
    ) AS cpu_utilization_percent,

    memory_capacity_mib,
    memory_allocated_mib,

    ROUND(
        100.0 * memory_allocated_mib
        / memory_capacity_mib,
        2
    ) AS memory_utilization_percent

FROM nodes
ORDER BY node_name;

-- ============================================================
-- 27. VALIDATION: DESIRED VERSUS ACTUAL REPLICAS
-- ============================================================

SELECT
    deployment_name,
    desired_replicas,
    current_replicas,
    ready_replicas,
    unavailable_replicas,
    CASE
        WHEN ready_replicas = desired_replicas
            THEN 'AVAILABLE'
        ELSE 'DEGRADED'
    END AS availability_status
FROM deployment_status;

-- ============================================================
-- 28. EVALUATION: CPU METRICS
-- ============================================================

SELECT
    p.pod_name,
    AVG(m.cpu_usage_millicores) AS average_cpu_millicores,
    MAX(m.cpu_usage_millicores) AS peak_cpu_millicores,
    AVG(m.memory_usage_mib) AS average_memory_mib
FROM pod_metrics m
JOIN pods p
    ON p.pod_id = m.pod_id
GROUP BY p.pod_id, p.pod_name
ORDER BY average_cpu_millicores DESC;

-- ============================================================
-- 29. EVALUATION: AUTOSCALING
-- ============================================================

SELECT calculate_desired_replicas(
    3,
    90,
    60,
    2,
    8
) AS recommended_replicas;

-- ============================================================
-- 30. WORKFLOW PROCESSING: MANUAL SCALE
-- ============================================================

CALL scale_deployment(
    (
        SELECT deployment_id
        FROM deployments
        WHERE deployment_name = 'inventory-api'
    ),
    5,
    'Manual'
);

-- The procedure records a scaling decision.
SELECT *
FROM scaling_decisions
ORDER BY created_at DESC;

-- ============================================================
-- 31. WORKFLOW PROCESSING: DEPLOYMENT REVISION
-- ============================================================

INSERT INTO deployment_revisions (
    deployment_id,
    revision_number,
    container_spec_id,
    change_description
)
SELECT
    d.deployment_id,
    d.revision + 1,
    cs.container_spec_id,
    'Application image updated to version 2.0'
FROM deployments d
JOIN container_specs cs
    ON cs.image = 'registry.example.com/inventory:2.0'
WHERE d.deployment_name = 'inventory-api'
ON CONFLICT (deployment_id, revision_number)
DO NOTHING;

-- ============================================================
-- 32. ELIGIBILITY DETERMINATION
-- A deployment is available when all desired replicas are ready.
-- ============================================================

SELECT
    deployment_name,
    desired_replicas,
    ready_replicas,
    CASE
        WHEN ready_replicas >= desired_replicas
            THEN TRUE
        ELSE FALSE
    END AS deployment_available
FROM deployment_status;

-- ============================================================
-- 33. FAILURE SIMULATION
-- A failed Pod is removed from readiness and resource allocation.
-- ============================================================

UPDATE pods
SET
    phase = 'Failed',
    ready = FALSE,
    terminated_at = CURRENT_TIMESTAMP
WHERE pod_name = 'inventory-api-3';

-- Verify resource accounting and degraded availability.
SELECT *
FROM deployment_status
WHERE deployment_name = 'inventory-api';

SELECT
    node_name,
    cpu_allocated,
    memory_allocated_mib
FROM nodes;

-- ============================================================
-- 34. TRANSACTIONAL SCALE OPERATION
-- ============================================================

BEGIN;

CALL scale_deployment(
    (
        SELECT deployment_id
        FROM deployments
        WHERE deployment_name = 'inventory-api'
    ),
    4,
    'Controller'
);

-- Verify the decision before committing.
SELECT *
FROM deployment_status
WHERE deployment_name = 'inventory-api';

COMMIT;

-- ============================================================
-- 35. OPERATIONAL EVENT REPORT
-- ============================================================

SELECT
    event_id,
    event_type,
    message,
    event_details,
    created_at
FROM workload_events
ORDER BY created_at DESC
LIMIT 100;

-- ============================================================
-- 36. WORKLOAD CAPACITY REPORT
-- ============================================================

WITH node_capacity AS (
    SELECT
        cluster_id,
        SUM(cpu_capacity) AS total_cpu,
        SUM(cpu_allocated) AS allocated_cpu,
        SUM(memory_capacity_mib) AS total_memory,
        SUM(memory_allocated_mib) AS allocated_memory
    FROM nodes
    GROUP BY cluster_id
)
SELECT
    c.cluster_name,
    nc.total_cpu,
    nc.allocated_cpu,
    nc.total_memory,
    nc.allocated_memory,
    ROUND(
        100.0 * nc.allocated_cpu / nc.total_cpu,
        2
    ) AS cpu_utilization_percent,
    ROUND(
        100.0 * nc.allocated_memory / nc.total_memory,
        2
    ) AS memory_utilization_percent
FROM node_capacity nc
JOIN clusters c
    ON c.cluster_id = nc.cluster_id;

-- ============================================================
-- 37. INTEGRITY CHECK
-- Compare recorded allocations with active Pod requirements.
-- ============================================================

SELECT
    n.node_name,
    n.cpu_allocated AS recorded_cpu,
    COALESCE(SUM(p.cpu_allocated), 0) AS calculated_cpu,
    n.memory_allocated_mib AS recorded_memory,
    COALESCE(SUM(p.memory_allocated_mib), 0) AS calculated_memory,
    CASE
        WHEN n.cpu_allocated =
             COALESCE(SUM(p.cpu_allocated), 0)
         AND n.memory_allocated_mib =
             COALESCE(SUM(p.memory_allocated_mib), 0)
        THEN 'CONSISTENT'
        ELSE 'INCONSISTENT'
    END AS integrity_status
FROM nodes n
LEFT JOIN pods p
    ON p.node_id = n.node_id
   AND p.phase = 'Running'
GROUP BY
    n.node_id,
    n.node_name,
    n.cpu_allocated,
    n.memory_allocated_mib;

COMMIT;
