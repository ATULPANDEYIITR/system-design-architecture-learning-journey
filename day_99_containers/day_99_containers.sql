-- ============================================================
-- DOCKER IMAGES AND CONTAINERS
-- PostgreSQL 15+
--
-- Relational container management and governance database.
--
-- Models:
-- 1. Registries and immutable images
-- 2. Image layers
-- 3. Image tags and digests
-- 4. Hosts and resource capacity
-- 5. Containers and lifecycle transitions
-- 6. Port mappings
-- 7. Environment configuration
-- 8. Persistent volumes
-- 9. Container networks
-- 10. Status checks and health monitoring
-- 11. Security scanning
-- 12. Deployment policies
-- 13. Approval requirements
-- 14. Deployment eligibility
-- 15. Runtime events and audit history
--
-- All timestamps use TIMESTAMPTZ.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS container_platform;

SET search_path TO container_platform, public;

-- ============================================================
-- ENUM TYPES
-- ============================================================

CREATE TYPE image_status AS ENUM (
    'available',
    'quarantined',
    'deleted'
);

CREATE TYPE container_state AS ENUM (
    'created',
    'running',
    'paused',
    'stopped',
    'failed',
    'removed'
);

CREATE TYPE restart_policy AS ENUM (
    'no',
    'always',
    'on-failure',
    'unless-stopped'
);

CREATE TYPE severity_level AS ENUM (
    'low',
    'medium',
    'high',
    'critical'
);

CREATE TYPE check_status AS ENUM (
    'pending',
    'passed',
    'failed'
);

CREATE TYPE approval_status AS ENUM (
    'pending',
    'approved',
    'rejected',
    'dismissed'
);

CREATE TYPE network_driver AS ENUM (
    'bridge',
    'overlay',
    'host',
    'none'
);

-- ============================================================
-- REGISTRIES
-- ============================================================

CREATE TABLE image_registries (
    registry_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    registry_name VARCHAR(150) NOT NULL UNIQUE,

    registry_url TEXT NOT NULL UNIQUE,

    is_trusted BOOLEAN NOT NULL DEFAULT FALSE,

    requires_authentication BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_registry_url CHECK (
        registry_url ~ '^https?://'
    )
);

-- ============================================================
-- IMAGE REPOSITORIES
-- ============================================================

CREATE TABLE image_repositories (
    repository_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    registry_id BIGINT NOT NULL
        REFERENCES image_registries(registry_id),

    repository_name VARCHAR(255) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (registry_id, repository_name)
);

-- ============================================================
-- IMMUTABLE IMAGE IDENTITIES
-- ============================================================

CREATE TABLE images (
    image_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    repository_id BIGINT NOT NULL
        REFERENCES image_repositories(repository_id),

    digest VARCHAR(80) NOT NULL UNIQUE,

    architecture VARCHAR(20) NOT NULL,

    operating_system VARCHAR(30) NOT NULL DEFAULT 'linux',

    total_size_bytes BIGINT NOT NULL,

    vulnerability_count INTEGER NOT NULL DEFAULT 0,

    maximum_severity severity_level NOT NULL DEFAULT 'low',

    status image_status NOT NULL DEFAULT 'available',

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_image_digest CHECK (
        digest ~ '^sha256:[a-f0-9]{64}$'
    ),

    CONSTRAINT valid_image_size CHECK (
        total_size_bytes >= 0
    ),

    CONSTRAINT valid_vulnerability_count CHECK (
        vulnerability_count >= 0
    ),

    CONSTRAINT valid_architecture CHECK (
        architecture IN ('amd64', 'arm64', '386', 'ppc64le', 's390x')
    )
);

CREATE INDEX idx_images_repository_status
ON images(repository_id, status);

CREATE INDEX idx_images_security
ON images(vulnerability_count, maximum_severity);

-- ============================================================
-- IMAGE TAGS
-- Tags are mutable references.
-- Image digests provide immutable content identity.
-- ============================================================

CREATE TABLE image_tags (
    tag_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    repository_id BIGINT NOT NULL
        REFERENCES image_repositories(repository_id),

    image_id BIGINT NOT NULL
        REFERENCES images(image_id),

    tag_name VARCHAR(128) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (repository_id, tag_name)
);

CREATE INDEX idx_image_tags_image
ON image_tags(image_id);

-- ============================================================
-- IMAGE LAYERS
-- ============================================================

CREATE TABLE image_layers (
    layer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    image_id BIGINT NOT NULL
        REFERENCES images(image_id) ON DELETE CASCADE,

    layer_order INTEGER NOT NULL,

    layer_digest VARCHAR(80) NOT NULL,

    size_bytes BIGINT NOT NULL,

    instruction TEXT NOT NULL,

    UNIQUE (image_id, layer_order),

    CONSTRAINT valid_layer_order CHECK (layer_order >= 0),

    CONSTRAINT valid_layer_size CHECK (size_bytes >= 0),

    CONSTRAINT valid_layer_digest CHECK (
        layer_digest ~ '^sha256:[a-f0-9]{64}$'
    )
);

CREATE INDEX idx_image_layers_image
ON image_layers(image_id, layer_order);

-- ============================================================
-- HOSTS
-- ============================================================

CREATE TABLE hosts (
    host_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    hostname VARCHAR(150) NOT NULL UNIQUE,

    architecture VARCHAR(20) NOT NULL,

    total_cpu_cores NUMERIC(8,2) NOT NULL,

    total_memory_mb BIGINT NOT NULL,

    operating_system VARCHAR(30) NOT NULL DEFAULT 'linux',

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (total_cpu_cores > 0),

    CHECK (total_memory_mb >= 16)
);

-- ============================================================
-- DEPLOYMENT POLICIES
-- ============================================================

CREATE TABLE deployment_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(150) NOT NULL UNIQUE,

    maximum_vulnerabilities INTEGER NOT NULL DEFAULT 0,

    maximum_severity severity_level NOT NULL DEFAULT 'low',

    minimum_memory_mb INTEGER NOT NULL DEFAULT 128,

    maximum_cpu_cores NUMERIC(8,2) NOT NULL DEFAULT 8,

    require_digest_pinning BOOLEAN NOT NULL DEFAULT TRUE,

    require_trusted_registry BOOLEAN NOT NULL DEFAULT TRUE,

    prohibit_privileged BOOLEAN NOT NULL DEFAULT TRUE,

    require_non_root BOOLEAN NOT NULL DEFAULT TRUE,

    require_read_only_root BOOLEAN NOT NULL DEFAULT TRUE,

    require_healthy_image BOOLEAN NOT NULL DEFAULT TRUE,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (maximum_vulnerabilities >= 0),

    CHECK (minimum_memory_mb >= 16),

    CHECK (maximum_cpu_cores > 0)
);

-- ============================================================
-- APPROVAL REQUIREMENTS
-- ============================================================

CREATE TABLE approval_requirements (
    requirement_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_id BIGINT NOT NULL
        REFERENCES deployment_policies(policy_id) ON DELETE CASCADE,

    required_approvals INTEGER NOT NULL DEFAULT 1,

    require_security_approval BOOLEAN NOT NULL DEFAULT TRUE,

    require_operations_approval BOOLEAN NOT NULL DEFAULT TRUE,

    approval_expiry_hours INTEGER NOT NULL DEFAULT 24,

    UNIQUE (policy_id),

    CHECK (required_approvals >= 0),

    CHECK (approval_expiry_hours > 0)
);

-- ============================================================
-- REVIEWERS
-- ============================================================

CREATE TABLE reviewers (
    reviewer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    username VARCHAR(100) NOT NULL UNIQUE,

    reviewer_role VARCHAR(50) NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (
        reviewer_role IN (
            'security',
            'operations',
            'platform',
            'administrator'
        )
    )
);

-- ============================================================
-- VOLUMES
-- ============================================================

CREATE TABLE volumes (
    volume_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    volume_name VARCHAR(150) NOT NULL UNIQUE,

    driver VARCHAR(50) NOT NULL DEFAULT 'local',

    storage_capacity_mb BIGINT NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (storage_capacity_mb > 0)
);

-- ============================================================
-- NETWORKS
-- ============================================================

CREATE TABLE container_networks (
    network_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    network_name VARCHAR(150) NOT NULL UNIQUE,

    driver network_driver NOT NULL DEFAULT 'bridge',

    subnet CIDR,

    internal_network BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ============================================================
-- CONTAINERS
-- ============================================================

CREATE TABLE containers (
    container_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_uuid UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    container_name VARCHAR(150) NOT NULL UNIQUE,

    image_id BIGINT NOT NULL
        REFERENCES images(image_id),

    host_id BIGINT NOT NULL
        REFERENCES hosts(host_id),

    policy_id BIGINT NOT NULL
        REFERENCES deployment_policies(policy_id),

    state container_state NOT NULL DEFAULT 'created',

    restart_policy restart_policy NOT NULL DEFAULT 'no',

    allocated_cpu NUMERIC(8,2) NOT NULL,

    allocated_memory_mb INTEGER NOT NULL,

    privileged BOOLEAN NOT NULL DEFAULT FALSE,

    runs_as_root BOOLEAN NOT NULL DEFAULT FALSE,

    read_only_root BOOLEAN NOT NULL DEFAULT TRUE,

    digest_pinned BOOLEAN NOT NULL DEFAULT TRUE,

    health_status VARCHAR(20) NOT NULL DEFAULT 'starting',

    restart_count INTEGER NOT NULL DEFAULT 0,

    exit_code INTEGER,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    started_at TIMESTAMPTZ,

    stopped_at TIMESTAMPTZ,

    CONSTRAINT valid_container_cpu CHECK (
        allocated_cpu > 0
    ),

    CONSTRAINT valid_container_memory CHECK (
        allocated_memory_mb >= 16
    ),

    CONSTRAINT valid_restart_count CHECK (
        restart_count >= 0
    ),

    CONSTRAINT valid_exit_code CHECK (
        exit_code IS NULL OR exit_code BETWEEN 0 AND 255
    ),

    CONSTRAINT valid_health_status CHECK (
        health_status IN (
            'starting',
            'healthy',
            'unhealthy',
            'stopped',
            'removed'
        )
    )
);

CREATE INDEX idx_containers_host_state
ON containers(host_id, state);

CREATE INDEX idx_containers_image
ON containers(image_id);

CREATE INDEX idx_containers_policy_state
ON containers(policy_id, state);

CREATE INDEX idx_containers_created
ON containers(created_at DESC);

-- ============================================================
-- CONTAINER PORT MAPPINGS
-- ============================================================

CREATE TABLE container_ports (
    port_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    host_port INTEGER NOT NULL,

    container_port INTEGER NOT NULL,

    protocol VARCHAR(10) NOT NULL DEFAULT 'tcp',

    CHECK (host_port BETWEEN 1 AND 65535),

    CHECK (container_port BETWEEN 1 AND 65535),

    CHECK (protocol IN ('tcp', 'udp'))
);

CREATE INDEX idx_container_ports_host
ON container_ports(host_port, protocol);

-- ============================================================
-- CONTAINER ENVIRONMENT VARIABLES
-- Sensitive values must be stored as secret references,
-- not plaintext production credentials.
-- ============================================================

CREATE TABLE container_environment (
    environment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    variable_name VARCHAR(150) NOT NULL,

    variable_value TEXT,

    secret_reference TEXT,

    UNIQUE (container_id, variable_name),

    CHECK (
        (variable_value IS NOT NULL AND secret_reference IS NULL)
        OR
        (variable_value IS NULL AND secret_reference IS NOT NULL)
    )
);

-- ============================================================
-- CONTAINER VOLUME ATTACHMENTS
-- ============================================================

CREATE TABLE container_volume_attachments (
    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    volume_id BIGINT NOT NULL
        REFERENCES volumes(volume_id),

    container_mount_path TEXT NOT NULL,

    read_only BOOLEAN NOT NULL DEFAULT FALSE,

    PRIMARY KEY (container_id, volume_id, container_mount_path),

    CHECK (
        container_mount_path LIKE '/%'
        AND container_mount_path NOT LIKE '%/../%'
    )
);

-- ============================================================
-- CONTAINER NETWORK MEMBERSHIPS
-- ============================================================

CREATE TABLE container_network_memberships (
    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    network_id BIGINT NOT NULL
        REFERENCES container_networks(network_id) ON DELETE CASCADE,

    ip_address INET,

    PRIMARY KEY (container_id, network_id),

    UNIQUE (network_id, ip_address)
);

-- ============================================================
-- IMAGE SECURITY SCANS
-- ============================================================

CREATE TABLE image_scans (
    scan_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    image_id BIGINT NOT NULL
        REFERENCES images(image_id),

    scanner_name VARCHAR(100) NOT NULL,

    vulnerabilities_found INTEGER NOT NULL,

    maximum_severity severity_level NOT NULL,

    passed BOOLEAN NOT NULL,

    scanned_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (vulnerabilities_found >= 0)
);

CREATE INDEX idx_image_scans_latest
ON image_scans(image_id, scanned_at DESC);

-- ============================================================
-- CONTAINER REVIEWS
-- ============================================================

CREATE TABLE container_reviews (
    review_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    reviewer_id BIGINT NOT NULL
        REFERENCES reviewers(reviewer_id),

    status approval_status NOT NULL DEFAULT 'pending',

    comment TEXT,

    reviewed_at TIMESTAMPTZ,

    UNIQUE (container_id, reviewer_id),

    CHECK (
        comment IS NULL OR length(comment) <= 2000
    )
);

CREATE INDEX idx_container_reviews_status
ON container_reviews(container_id, status);

-- ============================================================
-- AUTOMATED STATUS CHECKS
-- ============================================================

CREATE TABLE container_status_checks (
    check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    check_name VARCHAR(150) NOT NULL,

    status check_status NOT NULL DEFAULT 'pending',

    execution_duration_ms INTEGER,

    details TEXT,

    executed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (container_id, check_name),

    CHECK (
        execution_duration_ms IS NULL OR execution_duration_ms >= 0
    )
);

CREATE INDEX idx_status_checks_container
ON container_status_checks(container_id, status);

-- ============================================================
-- AUDIT EVENTS
-- ============================================================

CREATE TABLE container_audit_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_id BIGINT
        REFERENCES containers(container_id) ON DELETE SET NULL,

    image_id BIGINT
        REFERENCES images(image_id) ON DELETE SET NULL,

    event_type VARCHAR(100) NOT NULL,

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_audit_events_time
ON container_audit_events(occurred_at DESC);

CREATE INDEX idx_audit_events_container
ON container_audit_events(container_id, occurred_at DESC);

CREATE INDEX idx_audit_events_details
ON container_audit_events USING GIN(details);

-- ============================================================
-- DEPLOYMENT ELIGIBILITY RESULTS
-- ============================================================

CREATE TABLE deployment_eligibility (
    eligibility_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    container_id BIGINT NOT NULL
        REFERENCES containers(container_id) ON DELETE CASCADE,

    eligible BOOLEAN NOT NULL,

    violations JSONB NOT NULL DEFAULT '[]'::jsonb,

    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (jsonb_typeof(violations) = 'array')
);

CREATE INDEX idx_eligibility_latest
ON deployment_eligibility(container_id, evaluated_at DESC);

-- ============================================================
-- LIFECYCLE TRANSITION ENFORCEMENT
-- ============================================================

CREATE OR REPLACE FUNCTION enforce_container_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.state = 'created' AND NEW.state IN ('running', 'removed'))
        OR
        (OLD.state = 'running' AND NEW.state IN ('paused', 'stopped', 'failed', 'removed'))
        OR
        (OLD.state = 'paused' AND NEW.state IN ('running', 'stopped', 'failed', 'removed'))
        OR
        (OLD.state = 'stopped' AND NEW.state IN ('running', 'removed'))
        OR
        (OLD.state = 'failed' AND NEW.state IN ('running', 'removed'))
    ) THEN
        RAISE EXCEPTION
            'Invalid container transition: % -> %',
            OLD.state,
            NEW.state;
    END IF;

    IF NEW.state = 'running' THEN
        NEW.started_at = CURRENT_TIMESTAMP;
        NEW.stopped_at = NULL;
    END IF;

    IF NEW.state IN ('stopped', 'failed') THEN
        NEW.stopped_at = CURRENT_TIMESTAMP;
        NEW.health_status = 'stopped';
    END IF;

    IF NEW.state = 'removed' THEN
        NEW.health_status = 'removed';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_container_lifecycle
BEFORE UPDATE OF state
ON containers
FOR EACH ROW
EXECUTE FUNCTION enforce_container_transition();

-- ============================================================
-- AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION audit_container_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO container_audit_events (
        container_id,
        image_id,
        event_type,
        details
    )
    VALUES (
        NEW.container_id,
        NEW.image_id,
        'CONTAINER_STATE_CHANGE',
        jsonb_build_object(
            'old_state', OLD.state,
            'new_state', NEW.state,
            'container_name', NEW.container_name
        )
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_container_audit
AFTER UPDATE OF state
ON containers
FOR EACH ROW
WHEN (OLD.state IS DISTINCT FROM NEW.state)
EXECUTE FUNCTION audit_container_changes();

-- ============================================================
-- SECURITY AND RESOURCE ELIGIBILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_container_deployment(
    p_container_id BIGINT
)
RETURNS TABLE (
    eligible BOOLEAN,
    violations JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    c RECORD;
    p RECORD;
    i RECORD;
    r RECORD;

    problems JSONB := '[]'::jsonb;
BEGIN
    SELECT
        ct.*,
        h.architecture AS host_architecture,
        h.total_cpu_cores,
        h.total_memory_mb
    INTO c
    FROM containers ct
    JOIN hosts h ON h.host_id = ct.host_id
    WHERE ct.container_id = p_container_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Container % does not exist', p_container_id;
    END IF;

    SELECT *
    INTO p
    FROM deployment_policies
    WHERE policy_id = c.policy_id
      AND is_active = TRUE;

    IF NOT FOUND THEN
        problems := problems || jsonb_build_array(
            'NO_ACTIVE_DEPLOYMENT_POLICY'
        );

        RETURN QUERY SELECT FALSE, problems;
        RETURN;
    END IF;

    SELECT *
    INTO i
    FROM images
    WHERE image_id = c.image_id;

    IF i.status <> 'available' THEN
        problems := problems || jsonb_build_array(
            'IMAGE_NOT_AVAILABLE'
        );
    END IF;

    IF i.vulnerability_count > p.maximum_vulnerabilities THEN
        problems := problems || jsonb_build_array(
            'VULNERABILITY_LIMIT_EXCEEDED'
        );
    END IF;

    IF
        CASE i.maximum_severity
            WHEN 'low' THEN 1
            WHEN 'medium' THEN 2
            WHEN 'high' THEN 3
            WHEN 'critical' THEN 4
        END
        >
        CASE p.maximum_severity
            WHEN 'low' THEN 1
            WHEN 'medium' THEN 2
            WHEN 'high' THEN 3
            WHEN 'critical' THEN 4
        END
    THEN
        problems := problems || jsonb_build_array(
            'IMAGE_SEVERITY_EXCEEDED'
        );
    END IF;

    IF i.architecture <> c.host_architecture THEN
        problems := problems || jsonb_build_array(
            'ARCHITECTURE_MISMATCH'
        );
    END IF;

    IF c.allocated_cpu > p.maximum_cpu_cores THEN
        problems := problems || jsonb_build_array(
            'CPU_POLICY_EXCEEDED'
        );
    END IF;

    IF c.allocated_memory_mb < p.minimum_memory_mb THEN
        problems := problems || jsonb_build_array(
            'MEMORY_POLICY_VIOLATION'
        );
    END IF;

    IF c.allocated_cpu > c.total_cpu_cores THEN
        problems := problems || jsonb_build_array(
            'HOST_CPU_CAPACITY_EXCEEDED'
        );
    END IF;

    IF c.allocated_memory_mb > c.total_memory_mb THEN
        problems := problems || jsonb_build_array(
            'HOST_MEMORY_CAPACITY_EXCEEDED'
        );
    END IF;

    IF p.require_digest_pinning AND NOT c.digest_pinned THEN
        problems := problems || jsonb_build_array(
            'DIGEST_PINNING_REQUIRED'
        );
    END IF;

    IF p.prohibit_privileged AND c.privileged THEN
        problems := problems || jsonb_build_array(
            'PRIVILEGED_MODE_PROHIBITED'
        );
    END IF;

    IF p.require_non_root AND c.runs_as_root THEN
        problems := problems || jsonb_build_array(
            'ROOT_EXECUTION_PROHIBITED'
        );
    END IF;

    IF p.require_read_only_root AND NOT c.read_only_root THEN
        problems := problems || jsonb_build_array(
            'READ_ONLY_ROOT_REQUIRED'
        );
    END IF;

    IF p.require_trusted_registry THEN
        IF NOT EXISTS (
            SELECT 1
            FROM image_repositories ir
            JOIN image_registries rg
                ON rg.registry_id = ir.registry_id
            WHERE ir.repository_id = i.repository_id
              AND rg.is_trusted
        ) THEN
            problems := problems || jsonb_build_array(
                'UNTRUSTED_IMAGE_REGISTRY'
            );
        END IF;
    END IF;

    IF p.require_healthy_image THEN
        IF NOT EXISTS (
            SELECT 1
            FROM image_scans s
            WHERE s.image_id = i.image_id
              AND s.passed
              AND s.scanned_at >= CURRENT_TIMESTAMP - INTERVAL '30 days'
        ) THEN
            problems := problems || jsonb_build_array(
                'CURRENT_SECURITY_SCAN_REQUIRED'
            );
        END IF;
    END IF;

    RETURN QUERY
    SELECT jsonb_array_length(problems) = 0, problems;
END;
$$;

-- ============================================================
-- APPROVAL AND STATUS CHECK ELIGIBILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_deployment_governance(
    p_container_id BIGINT
)
RETURNS TABLE (
    eligible BOOLEAN,
    violations JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    c RECORD;
    req RECORD;

    approved_count INTEGER := 0;

    problems JSONB := '[]'::jsonb;
BEGIN
    SELECT *
    INTO c
    FROM containers
    WHERE container_id = p_container_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Container not found';
    END IF;

    SELECT ar.*
    INTO req
    FROM approval_requirements ar
    JOIN deployment_policies dp
        ON dp.policy_id = ar.policy_id
    WHERE ar.policy_id = c.policy_id
      AND dp.is_active;

    IF NOT FOUND THEN
        problems := problems || jsonb_build_array(
            'APPROVAL_REQUIREMENT_MISSING'
        );

        RETURN QUERY SELECT FALSE, problems;
        RETURN;
    END IF;

    SELECT COUNT(*)
    INTO approved_count
    FROM container_reviews cr
    JOIN reviewers r
        ON r.reviewer_id = cr.reviewer_id
    WHERE cr.container_id = p_container_id
      AND cr.status = 'approved'
      AND r.is_active
      AND (
          cr.reviewed_at IS NOT NULL
          AND cr.reviewed_at >=
              CURRENT_TIMESTAMP -
              make_interval(hours => req.approval_expiry_hours)
      );

    IF approved_count < req.required_approvals THEN
        problems := problems || jsonb_build_array(
            'INSUFFICIENT_CURRENT_APPROVALS'
        );
    END IF;

    IF EXISTS (
        SELECT 1
        FROM container_reviews cr
        WHERE cr.container_id = p_container_id
          AND cr.status = 'rejected'
    ) THEN
        problems := problems || jsonb_build_array(
            'REVIEW_REJECTED'
        );
    END IF;

    IF req.require_security_approval AND NOT EXISTS (
        SELECT 1
        FROM container_reviews cr
        JOIN reviewers r
            ON r.reviewer_id = cr.reviewer_id
        WHERE cr.container_id = p_container_id
          AND cr.status = 'approved'
          AND r.reviewer_role = 'security'
          AND r.is_active
    ) THEN
        problems := problems || jsonb_build_array(
            'SECURITY_APPROVAL_REQUIRED'
        );
    END IF;

    IF req.require_operations_approval AND NOT EXISTS (
        SELECT 1
        FROM container_reviews cr
        JOIN reviewers r
            ON r.reviewer_id = cr.reviewer_id
        WHERE cr.container_id = p_container_id
          AND cr.status = 'approved'
          AND r.reviewer_role = 'operations'
          AND r.is_active
    ) THEN
        problems := problems || jsonb_build_array(
            'OPERATIONS_APPROVAL_REQUIRED'
        );
    END IF;

    IF EXISTS (
        SELECT 1
        FROM container_status_checks sc
        WHERE sc.container_id = p_container_id
          AND sc.status <> 'passed'
    ) THEN
        problems := problems || jsonb_build_array(
            'STATUS_CHECK_NOT_PASSED'
        );
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM container_status_checks sc
        WHERE sc.container_id = p_container_id
    ) THEN
        problems := problems || jsonb_build_array(
            'STATUS_CHECKS_MISSING'
        );
    END IF;

    RETURN QUERY
    SELECT jsonb_array_length(problems) = 0, problems;
END;
$$;

-- ============================================================
-- COMBINED DEPLOYMENT ELIGIBILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_full_deployment(
    p_container_id BIGINT
)
RETURNS TABLE (
    eligible BOOLEAN,
    violations JSONB
)
LANGUAGE plpgsql
AS $$
DECLARE
    security_result RECORD;
    governance_result RECORD;

    problems JSONB := '[]'::jsonb;
BEGIN
    SELECT *
    INTO security_result
    FROM evaluate_container_deployment(p_container_id);

    SELECT *
    INTO governance_result
    FROM evaluate_deployment_governance(p_container_id);

    problems := problems || security_result.violations;
    problems := problems || governance_result.violations;

    RETURN QUERY
    SELECT
        jsonb_array_length(problems) = 0,
        problems;
END;
$$;

-- ============================================================
-- RESOURCE CAPACITY REPORTING VIEW
-- ============================================================

CREATE VIEW host_resource_utilization AS
SELECT
    h.host_id,
    h.hostname,
    h.total_cpu_cores,
    COALESCE(
        SUM(c.allocated_cpu) FILTER (
            WHERE c.state IN ('running', 'paused')
        ),
        0
    ) AS used_cpu_cores,
    h.total_cpu_cores - COALESCE(
        SUM(c.allocated_cpu) FILTER (
            WHERE c.state IN ('running', 'paused')
        ),
        0
    ) AS available_cpu_cores,
    h.total_memory_mb,
    COALESCE(
        SUM(c.allocated_memory_mb) FILTER (
            WHERE c.state IN ('running', 'paused')
        ),
        0
    ) AS used_memory_mb,
    h.total_memory_mb - COALESCE(
        SUM(c.allocated_memory_mb) FILTER (
            WHERE c.state IN ('running', 'paused')
        ),
        0
    ) AS available_memory_mb,
    COUNT(c.container_id) FILTER (
        WHERE c.state = 'running'
    ) AS running_containers
FROM hosts h
LEFT JOIN containers c
    ON c.host_id = h.host_id
GROUP BY
    h.host_id,
    h.hostname,
    h.total_cpu_cores,
    h.total_memory_mb;

-- ============================================================
-- IMAGE INVENTORY VIEW
-- ============================================================

CREATE VIEW image_inventory AS
SELECT
    i.image_id,
    rg.registry_name,
    ir.repository_name,
    i.digest,
    i.architecture,
    i.total_size_bytes,
    i.vulnerability_count,
    i.maximum_severity,
    i.status,
    COUNT(DISTINCT t.tag_id) AS tag_count,
    COUNT(DISTINCT c.container_id) FILTER (
        WHERE c.state <> 'removed'
    ) AS dependent_containers
FROM images i
JOIN image_repositories ir
    ON ir.repository_id = i.repository_id
JOIN image_registries rg
    ON rg.registry_id = ir.registry_id
LEFT JOIN image_tags t
    ON t.image_id = i.image_id
LEFT JOIN containers c
    ON c.image_id = i.image_id
GROUP BY
    i.image_id,
    rg.registry_name,
    ir.repository_name,
    i.digest,
    i.architecture,
    i.total_size_bytes,
    i.vulnerability_count,
    i.maximum_severity,
    i.status;

-- ============================================================
-- DEPLOYMENT EVALUATION PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE process_deployment(
    p_container_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    result RECORD;
BEGIN
    SELECT *
    INTO result
    FROM evaluate_full_deployment(p_container_id);

    INSERT INTO deployment_eligibility (
        container_id,
        eligible,
        violations
    )
    VALUES (
        p_container_id,
        result.eligible,
        result.violations
    );

    IF NOT result.eligible THEN
        INSERT INTO container_audit_events (
            container_id,
            event_type,
            details
        )
        VALUES (
            p_container_id,
            'DEPLOYMENT_REJECTED',
            jsonb_build_object(
                'violations',
                result.violations
            )
        );
    ELSE
        INSERT INTO container_audit_events (
            container_id,
            event_type,
            details
        )
        VALUES (
            p_container_id,
            'DEPLOYMENT_APPROVED',
            jsonb_build_object(
                'eligible',
                TRUE
            )
        );
    END IF;
END;
$$;

-- ============================================================
-- SAMPLE REGISTRIES
-- ============================================================

INSERT INTO image_registries (
    registry_name,
    registry_url,
    is_trusted
)
VALUES
(
    'Enterprise Registry',
    'https://registry.enterprise.example',
    TRUE
),
(
    'External Registry',
    'https://registry.external.example',
    FALSE
);

-- ============================================================
-- SAMPLE IMAGE REPOSITORIES
-- ============================================================

INSERT INTO image_repositories (
    registry_id,
    repository_name
)
SELECT registry_id, 'enterprise/api'
FROM image_registries
WHERE registry_name = 'Enterprise Registry';

INSERT INTO image_repositories (
    registry_id,
    repository_name
)
SELECT registry_id, 'external/unsafe-api'
FROM image_registries
WHERE registry_name = 'External Registry';

-- ============================================================
-- SAMPLE IMAGES
-- Digests are fixed 64-character hexadecimal identifiers.
-- ============================================================

INSERT INTO images (
    repository_id,
    digest,
    architecture,
    operating_system,
    total_size_bytes,
    vulnerability_count,
    maximum_severity
)
SELECT
    repository_id,
    'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    'amd64',
    'linux',
    358400,
    0,
    'low'
FROM image_repositories
WHERE repository_name = 'enterprise/api';

INSERT INTO images (
    repository_id,
    digest,
    architecture,
    operating_system,
    total_size_bytes,
    vulnerability_count,
    maximum_severity
)
SELECT
    repository_id,
    'sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    'amd64',
    'linux',
    512000,
    5,
    'high'
FROM image_repositories
WHERE repository_name = 'external/unsafe-api';

-- ============================================================
-- IMAGE TAGS
-- ============================================================

INSERT INTO image_tags (
    repository_id,
    image_id,
    tag_name
)
SELECT
    ir.repository_id,
    i.image_id,
    '1.0.0'
FROM images i
JOIN image_repositories ir
    ON ir.repository_id = i.repository_id
WHERE ir.repository_name = 'enterprise/api';

INSERT INTO image_tags (
    repository_id,
    image_id,
    tag_name
)
SELECT
    ir.repository_id,
    i.image_id,
    'unsafe-1.0'
FROM images i
JOIN image_repositories ir
    ON ir.repository_id = i.repository_id
WHERE ir.repository_name = 'external/unsafe-api';

-- ============================================================
-- IMAGE LAYERS
-- ============================================================

INSERT INTO image_layers (
    image_id,
    layer_order,
    layer_digest,
    size_bytes,
    instruction
)
SELECT
    image_id,
    0,
    'sha256:1111111111111111111111111111111111111111111111111111111111111111',
    102400,
    'FROM python:3.13-slim'
FROM images
WHERE vulnerability_count = 0;

INSERT INTO image_layers (
    image_id,
    layer_order,
    layer_digest,
    size_bytes,
    instruction
)
SELECT
    image_id,
    1,
    'sha256:2222222222222222222222222222222222222222222222222222222222222222',
    204800,
    'RUN install application dependencies'
FROM images
WHERE vulnerability_count = 0;

INSERT INTO image_layers (
    image_id,
    layer_order,
    layer_digest,
    size_bytes,
    instruction
)
SELECT
    image_id,
    2,
    'sha256:3333333333333333333333333333333333333333333333333333333333333333',
    51200,
    'COPY application source'
FROM images
WHERE vulnerability_count = 0;

-- ============================================================
-- HOSTS
-- ============================================================

INSERT INTO hosts (
    hostname,
    architecture,
    total_cpu_cores,
    total_memory_mb
)
VALUES
('docker-host-01', 'amd64', 8, 16384),
('docker-host-02', 'amd64', 16, 32768);

-- ============================================================
-- DEPLOYMENT POLICIES
-- ============================================================

INSERT INTO deployment_policies (
    policy_name,
    maximum_vulnerabilities,
    maximum_severity,
    minimum_memory_mb,
    maximum_cpu_cores,
    require_digest_pinning,
    require_trusted_registry,
    prohibit_privileged,
    require_non_root,
    require_read_only_root,
    require_healthy_image
)
VALUES
(
    'production-security-policy',
    0,
    'low',
    128,
    4,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE
),
(
    'development-policy',
    5,
    'high',
    64,
    8,
    TRUE,
    FALSE,
    TRUE,
    TRUE,
    FALSE,
    FALSE
);

-- ============================================================
-- APPROVAL REQUIREMENTS
-- ============================================================

INSERT INTO approval_requirements (
    policy_id,
    required_approvals,
    require_security_approval,
    require_operations_approval,
    approval_expiry_hours
)
SELECT
    policy_id,
    2,
    TRUE,
    TRUE,
    24
FROM deployment_policies
WHERE policy_name = 'production-security-policy';

INSERT INTO approval_requirements (
    policy_id,
    required_approvals,
    require_security_approval,
    require_operations_approval,
    approval_expiry_hours
)
SELECT
    policy_id,
    1,
    FALSE,
    FALSE,
    48
FROM deployment_policies
WHERE policy_name = 'development-policy';

-- ============================================================
-- REVIEWERS
-- ============================================================

INSERT INTO reviewers (username, reviewer_role)
VALUES
('security-reviewer', 'security'),
('operations-reviewer', 'operations'),
('platform-reviewer', 'platform'),
('administrator', 'administrator');

-- ============================================================
-- VOLUMES
-- ============================================================

INSERT INTO volumes (
    volume_name,
    storage_capacity_mb
)
VALUES
('api-storage', 10240),
('database-storage', 51200);

-- ============================================================
-- NETWORKS
-- ============================================================

INSERT INTO container_networks (
    network_name,
    driver,
    subnet,
    internal_network
)
VALUES
(
    'backend-network',
    'bridge',
    '172.20.0.0/16',
    TRUE
),
(
    'frontend-network',
    'bridge',
    '172.21.0.0/16',
    FALSE
);

-- ============================================================
-- SECURITY SCANS
-- ============================================================

INSERT INTO image_scans (
    image_id,
    scanner_name,
    vulnerabilities_found,
    maximum_severity,
    passed
)
SELECT
    image_id,
    'enterprise-image-scanner',
    0,
    'low',
    TRUE
FROM images
WHERE vulnerability_count = 0;

INSERT INTO image_scans (
    image_id,
    scanner_name,
    vulnerabilities_found,
    maximum_severity,
    passed
)
SELECT
    image_id,
    'enterprise-image-scanner',
    5,
    'high',
    FALSE
FROM images
WHERE vulnerability_count > 0;

-- ============================================================
-- SAMPLE CONTAINERS
-- ============================================================

INSERT INTO containers (
    container_name,
    image_id,
    host_id,
    policy_id,
    state,
    restart_policy,
    allocated_cpu,
    allocated_memory_mb,
    privileged,
    runs_as_root,
    read_only_root,
    digest_pinned
)
SELECT
    'api-production',
    i.image_id,
    h.host_id,
    p.policy_id,
    'created',
    'on-failure',
    2.0,
    1024,
    FALSE,
    FALSE,
    TRUE,
    TRUE
FROM images i
JOIN image_repositories ir
    ON ir.repository_id = i.repository_id
JOIN hosts h
    ON h.hostname = 'docker-host-01'
JOIN deployment_policies p
    ON p.policy_name = 'production-security-policy'
WHERE ir.repository_name = 'enterprise/api';

INSERT INTO containers (
    container_name,
    image_id,
    host_id,
    policy_id,
    state,
    restart_policy,
    allocated_cpu,
    allocated_memory_mb,
    privileged,
    runs_as_root,
    read_only_root,
    digest_pinned
)
SELECT
    'api-development',
    i.image_id,
    h.host_id,
    p.policy_id,
    'created',
    'no',
    1.0,
    512,
    FALSE,
    FALSE,
    FALSE,
    TRUE
FROM images i
JOIN image_repositories ir
    ON ir.repository_id = i.repository_id
JOIN hosts h
    ON h.hostname = 'docker-host-01'
JOIN deployment_policies p
    ON p.policy_name = 'development-policy'
WHERE ir.repository_name = 'enterprise/api';

INSERT INTO containers (
    container_name,
    image_id,
    host_id,
    policy_id,
    state,
    restart_policy,
    allocated_cpu,
    allocated_memory_mb,
    privileged,
    runs_as_root,
    read_only_root,
    digest_pinned
)
SELECT
    'unsafe-production',
    i.image_id,
    h.host_id,
    p.policy_id,
    'created',
    'no',
    1.0,
    512,
    TRUE,
    TRUE,
    FALSE,
    FALSE
FROM images i
JOIN image_repositories ir
    ON ir.repository_id = i.repository_id
JOIN hosts h
    ON h.hostname = 'docker-host-01'
JOIN deployment_policies p
    ON p.policy_name = 'production-security-policy'
WHERE ir.repository_name = 'external/unsafe-api';

-- ============================================================
-- PORT MAPPINGS
-- ============================================================

INSERT INTO container_ports (
    container_id,
    host_port,
    container_port,
    protocol
)
SELECT container_id, 8080, 8000, 'tcp'
FROM containers
WHERE container_name = 'api-production';

INSERT INTO container_ports (
    container_id,
    host_port,
    container_port,
    protocol
)
SELECT container_id, 9000, 8000, 'tcp'
FROM containers
WHERE container_name = 'api-development';

-- ============================================================
-- ENVIRONMENT CONFIGURATION
-- ============================================================

INSERT INTO container_environment (
    container_id,
    variable_name,
    variable_value,
    secret_reference
)
SELECT
    container_id,
    'APP_ENV',
    'production',
    NULL
FROM containers
WHERE container_name = 'api-production';

INSERT INTO container_environment (
    container_id,
    variable_name,
    variable_value,
    secret_reference
)
SELECT
    container_id,
    'DATABASE_PASSWORD',
    NULL,
    'secret://production/database/password'
FROM containers
WHERE container_name = 'api-production';

-- ============================================================
-- VOLUME ATTACHMENTS
-- ============================================================

INSERT INTO container_volume_attachments (
    container_id,
    volume_id,
    container_mount_path,
    read_only
)
SELECT
    c.container_id,
    v.volume_id,
    '/app/data',
    FALSE
FROM containers c
JOIN volumes v
    ON v.volume_name = 'api-storage'
WHERE c.container_name = 'api-production';

-- ============================================================
-- NETWORK MEMBERSHIPS
-- ============================================================

INSERT INTO container_network_memberships (
    container_id,
    network_id,
    ip_address
)
SELECT
    c.container_id,
    n.network_id,
    '172.20.0.10'::inet
FROM containers c
JOIN container_networks n
    ON n.network_name = 'backend-network'
WHERE c.container_name = 'api-production';

-- ============================================================
-- APPROVAL DECISIONS
-- ============================================================

INSERT INTO container_reviews (
    container_id,
    reviewer_id,
    status,
    comment,
    reviewed_at
)
SELECT
    c.container_id,
    r.reviewer_id,
    'approved',
    'Security requirements satisfied',
    CURRENT_TIMESTAMP
FROM containers c
JOIN reviewers r
    ON r.username = 'security-reviewer'
WHERE c.container_name = 'api-production';

INSERT INTO container_reviews (
    container_id,
    reviewer_id,
    status,
    comment,
    reviewed_at
)
SELECT
    c.container_id,
    r.reviewer_id,
    'approved',
    'Operational configuration accepted',
    CURRENT_TIMESTAMP
FROM containers c
JOIN reviewers r
    ON r.username = 'operations-reviewer'
WHERE c.container_name = 'api-production';

-- ============================================================
-- AUTOMATED CHECK RESULTS
-- ============================================================

INSERT INTO container_status_checks (
    container_id,
    check_name,
    status,
    execution_duration_ms,
    details
)
SELECT
    container_id,
    'image-security-scan',
    'passed',
    1250,
    'No prohibited vulnerabilities detected'
FROM containers
WHERE container_name = 'api-production';

INSERT INTO container_status_checks (
    container_id,
    check_name,
    status,
    execution_duration_ms,
    details
)
SELECT
    container_id,
    'configuration-validation',
    'passed',
    150,
    'Runtime configuration validated'
FROM containers
WHERE container_name = 'api-production';

INSERT INTO container_status_checks (
    container_id,
    check_name,
    status,
    execution_duration_ms,
    details
)
SELECT
    container_id,
    'image-security-scan',
    'failed',
    1800,
    'Vulnerability policy violated'
FROM containers
WHERE container_name = 'unsafe-production';

-- ============================================================
-- DEPLOYMENT EVALUATION
-- ============================================================

CALL process_deployment(
    (
        SELECT container_id
        FROM containers
        WHERE container_name = 'api-production'
    )
);

CALL process_deployment(
    (
        SELECT container_id
        FROM containers
        WHERE container_name = 'unsafe-production'
    )
);

-- ============================================================
-- RETRIEVAL: IMAGE AND TAG INVENTORY
-- ============================================================

SELECT
    registry_name,
    repository_name,
    digest,
    architecture,
    total_size_bytes,
    vulnerability_count,
    maximum_severity,
    status,
    tag_count,
    dependent_containers
FROM image_inventory
ORDER BY repository_name;

-- ============================================================
-- RETRIEVAL: IMAGE LAYER BREAKDOWN
-- ============================================================

SELECT
    i.digest,
    l.layer_order,
    l.instruction,
    l.size_bytes,
    l.layer_digest
FROM images i
JOIN image_layers l
    ON l.image_id = i.image_id
ORDER BY i.image_id, l.layer_order;

-- ============================================================
-- RETRIEVAL: CONTAINER CONFIGURATION
-- ============================================================

SELECT
    c.container_name,
    c.state,
    i.digest,
    c.allocated_cpu,
    c.allocated_memory_mb,
    c.restart_policy,
    c.health_status,
    c.privileged,
    c.runs_as_root
FROM containers c
JOIN images i
    ON i.image_id = c.image_id
ORDER BY c.container_name;

-- ============================================================
-- VALIDATION: CONTAINERS THAT VIOLATE SECURITY POLICIES
-- ============================================================

SELECT
    c.container_name,
    result.eligible,
    result.violations
FROM containers c
CROSS JOIN LATERAL evaluate_container_deployment(
    c.container_id
) AS result
ORDER BY c.container_name;

-- ============================================================
-- EVALUATION: APPROVAL AND STATUS CHECK REQUIREMENTS
-- ============================================================

SELECT
    c.container_name,
    result.eligible,
    result.violations
FROM containers c
CROSS JOIN LATERAL evaluate_deployment_governance(
    c.container_id
) AS result
ORDER BY c.container_name;

-- ============================================================
-- REPORTING: FINAL DEPLOYMENT ELIGIBILITY
-- ============================================================

SELECT
    c.container_name,
    e.eligible,
    e.violations,
    e.evaluated_at
FROM deployment_eligibility e
JOIN containers c
    ON c.container_id = e.container_id
ORDER BY e.evaluated_at DESC;

-- ============================================================
-- AGGREGATION: CONTAINER STATES
-- ============================================================

SELECT
    state,
    COUNT(*) AS container_count,
    ROUND(SUM(allocated_cpu), 2) AS total_allocated_cpu,
    SUM(allocated_memory_mb) AS total_allocated_memory_mb
FROM containers
WHERE state <> 'removed'
GROUP BY state
ORDER BY state;

-- ============================================================
-- AGGREGATION: IMAGE VULNERABILITY DISTRIBUTION
-- ============================================================

SELECT
    maximum_severity,
    COUNT(*) AS image_count,
    SUM(vulnerability_count) AS total_vulnerabilities
FROM images
GROUP BY maximum_severity
ORDER BY maximum_severity;

-- ============================================================
-- HOST RESOURCE UTILIZATION
-- ============================================================

SELECT *
FROM host_resource_utilization
ORDER BY hostname;

-- ============================================================
-- NETWORK MEMBERSHIP REPORT
-- ============================================================

SELECT
    n.network_name,
    n.driver,
    c.container_name,
    m.ip_address
FROM container_networks n
JOIN container_network_memberships m
    ON m.network_id = n.network_id
JOIN containers c
    ON c.container_id = m.container_id
ORDER BY n.network_name, c.container_name;

-- ============================================================
-- AUDIT HISTORY
-- ============================================================

SELECT
    event_id,
    event_type,
    details,
    occurred_at
FROM container_audit_events
ORDER BY occurred_at DESC, event_id DESC;

-- ============================================================
-- CTE: CONTAINERS WITH UNRESOLVED CHECKS
-- ============================================================

WITH check_summary AS (
    SELECT
        container_id,
        COUNT(*) AS total_checks,
        COUNT(*) FILTER (
            WHERE status = 'passed'
        ) AS passed_checks,
        COUNT(*) FILTER (
            WHERE status = 'failed'
        ) AS failed_checks,
        COUNT(*) FILTER (
            WHERE status = 'pending'
        ) AS pending_checks
    FROM container_status_checks
    GROUP BY container_id
)
SELECT
    c.container_name,
    COALESCE(s.total_checks, 0) AS total_checks,
    COALESCE(s.passed_checks, 0) AS passed_checks,
    COALESCE(s.failed_checks, 0) AS failed_checks,
    COALESCE(s.pending_checks, 0) AS pending_checks
FROM containers c
LEFT JOIN check_summary s
    ON s.container_id = c.container_id
ORDER BY c.container_name;

-- ============================================================
-- CTE: IMAGE REUSE AND DEPLOYMENT EFFICIENCY
-- ============================================================

WITH image_usage AS (
    SELECT
        image_id,
        COUNT(*) FILTER (
            WHERE state <> 'removed'
        ) AS active_references,
        COUNT(*) FILTER (
            WHERE state = 'running'
        ) AS running_references
    FROM containers
    GROUP BY image_id
)
SELECT
    i.digest,
    i.total_size_bytes,
    COALESCE(u.active_references, 0) AS active_references,
    COALESCE(u.running_references, 0) AS running_references
FROM images i
LEFT JOIN image_usage u
    ON u.image_id = i.image_id
ORDER BY active_references DESC, i.digest;

-- ============================================================
-- TRANSACTIONAL LIFECYCLE PROCESSING
-- A deployment cannot start until governance is approved.
-- ============================================================

DO $$
DECLARE
    target_id BIGINT;
    eligibility RECORD;
BEGIN
    SELECT container_id
    INTO target_id
    FROM containers
    WHERE container_name = 'api-production';

    SELECT *
    INTO eligibility
    FROM evaluate_full_deployment(target_id);

    IF NOT eligibility.eligible THEN
        RAISE EXCEPTION
            'Deployment rejected: %',
            eligibility.violations;
    END IF;

    UPDATE containers
    SET state = 'running',
        health_status = 'healthy'
    WHERE container_id = target_id
      AND state = 'created';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Container is not in created state';
    END IF;

    INSERT INTO container_audit_events (
        container_id,
        event_type,
        details
    )
    VALUES (
        target_id,
        'DEPLOYMENT_STARTED',
        jsonb_build_object(
            'deployment_status',
            'running'
        )
    );
END;
$$;

-- ============================================================
-- TEST: INVALID LIFECYCLE TRANSITION
-- The nested exception block rolls back its own failed update.
-- ============================================================

DO $$
DECLARE
    target_id BIGINT;
BEGIN
    SELECT container_id
    INTO target_id
    FROM containers
    WHERE container_name = 'api-production';

    BEGIN
        UPDATE containers
        SET state = 'created'
        WHERE container_id = target_id;

        RAISE EXCEPTION 'Invalid transition was not rejected';

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLERRM = 'Invalid transition was not rejected' THEN
                RAISE;
            END IF;

            RAISE NOTICE 'Lifecycle validation passed: %', SQLERRM;
    END;
END;
$$;

-- ============================================================
-- TEST: INVALID RESOURCE CONFIGURATION
-- ============================================================

DO $$
BEGIN
    BEGIN
        INSERT INTO hosts (
            hostname,
            architecture,
            total_cpu_cores,
            total_memory_mb
        )
        VALUES (
            'invalid-host',
            'amd64',
            -2,
            1024
        );

        RAISE EXCEPTION 'Invalid host was accepted';

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'Resource constraint validation passed';
    END;
END;
$$;

-- ============================================================
-- PERFORMANCE: ACTIVE CONTAINER QUERY
-- ============================================================

SELECT
    container_name,
    state,
    allocated_cpu,
    allocated_memory_mb
FROM containers
WHERE host_id = (
    SELECT host_id
    FROM hosts
    WHERE hostname = 'docker-host-01'
)
AND state IN ('running', 'paused')
ORDER BY created_at DESC;

-- ============================================================
-- PERSISTENT VOLUME INVENTORY
-- ============================================================

SELECT
    v.volume_name,
    v.driver,
    v.storage_capacity_mb,
    COUNT(a.container_id) AS attached_containers
FROM volumes v
LEFT JOIN container_volume_attachments a
    ON a.volume_id = v.volume_id
GROUP BY
    v.volume_id,
    v.volume_name,
    v.driver,
    v.storage_capacity_mb
ORDER BY v.volume_name;

-- ============================================================
-- COMMIT
-- ============================================================

COMMIT;
