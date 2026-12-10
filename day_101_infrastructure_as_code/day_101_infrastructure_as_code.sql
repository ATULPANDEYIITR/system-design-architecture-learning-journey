/*
 * Infrastructure as Code
 * Terraform and Declarative Infrastructure
 *
 * PostgreSQL 17+
 *
 * Models:
 * - Organizations and infrastructure projects
 * - Terraform configurations
 * - Providers and environments
 * - Resources and dependencies
 * - Infrastructure state
 * - Plans and planned changes
 * - Deployment approvals
 * - Policy evaluations
 * - Apply operations
 * - Drift detection
 * - Deployment history
 *
 * The database is an infrastructure governance ledger.
 * Terraform remains responsible for provider execution.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS iac;

SET search_path TO iac, public;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ---------------------------------------------------------
-- ENUM TYPES
-- ---------------------------------------------------------

CREATE TYPE environment_type AS ENUM (
    'development',
    'testing',
    'staging',
    'production'
);

CREATE TYPE resource_type AS ENUM (
    'network',
    'security_group',
    'compute',
    'database',
    'storage',
    'load_balancer'
);

CREATE TYPE plan_status AS ENUM (
    'created',
    'validated',
    'approved',
    'rejected',
    'applying',
    'applied',
    'failed',
    'cancelled'
);

CREATE TYPE change_action AS ENUM (
    'create',
    'update',
    'replace',
    'delete',
    'no_op'
);

CREATE TYPE approval_status AS ENUM (
    'pending',
    'approved',
    'rejected',
    'revoked'
);

CREATE TYPE drift_status AS ENUM (
    'in_sync',
    'modified',
    'missing',
    'untracked'
);

-- ---------------------------------------------------------
-- ORGANIZATIONS
-- ---------------------------------------------------------

CREATE TABLE organizations (
    organization_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_name VARCHAR(150) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (length(trim(organization_name)) >= 3)
);

-- ---------------------------------------------------------
-- USERS
-- ---------------------------------------------------------

CREATE TABLE users (
    user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL
        REFERENCES organizations(organization_id),

    email VARCHAR(254) NOT NULL UNIQUE,
    display_name VARCHAR(150) NOT NULL,

    role VARCHAR(30) NOT NULL CHECK (
        role IN (
            'developer',
            'operator',
            'security_admin',
            'approver',
            'platform_admin'
        )
    ),

    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_users_organization
    ON users(organization_id, active);

-- ---------------------------------------------------------
-- INFRASTRUCTURE PROJECTS
-- ---------------------------------------------------------

CREATE TABLE projects (
    project_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    organization_id UUID NOT NULL
        REFERENCES organizations(organization_id),

    project_name VARCHAR(150) NOT NULL,
    description TEXT,

    repository_url TEXT NOT NULL,
    terraform_version VARCHAR(30) NOT NULL,

    created_by UUID NOT NULL REFERENCES users(user_id),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (organization_id, project_name),

    CHECK (terraform_version ~ '^[0-9]+\.[0-9]+\.[0-9]+$'),

    CHECK (repository_url LIKE 'https://%')
);

-- ---------------------------------------------------------
-- ENVIRONMENTS
-- ---------------------------------------------------------

CREATE TABLE environments (
    environment_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    project_id UUID NOT NULL REFERENCES projects(project_id)
        ON DELETE CASCADE,

    environment_name environment_type NOT NULL,

    cloud_provider VARCHAR(40) NOT NULL CHECK (
        cloud_provider IN (
            'aws',
            'azure',
            'google',
            'local'
        )
    ),

    cloud_region VARCHAR(60) NOT NULL,

    state_backend VARCHAR(30) NOT NULL CHECK (
        state_backend IN (
            's3',
            'azurerm',
            'gcs',
            'local'
        )
    ),

    state_locking_enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (project_id, environment_name)
);

-- ---------------------------------------------------------
-- TERRAFORM CONFIGURATION REVISIONS
-- ---------------------------------------------------------

CREATE TABLE configurations (
    configuration_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    project_id UUID NOT NULL REFERENCES projects(project_id),

    revision INTEGER NOT NULL CHECK (revision > 0),

    source_commit VARCHAR(64) NOT NULL,

    configuration_hash VARCHAR(64) NOT NULL,

    configuration_path TEXT NOT NULL,

    variables_schema JSONB NOT NULL DEFAULT '{}'::jsonb,

    created_by UUID NOT NULL REFERENCES users(user_id),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (project_id, revision),
    UNIQUE (project_id, configuration_hash),

    CHECK (jsonb_typeof(variables_schema) = 'object')
);

-- ---------------------------------------------------------
-- PROVIDER CONFIGURATION
-- ---------------------------------------------------------

CREATE TABLE providers (
    provider_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    project_id UUID NOT NULL REFERENCES projects(project_id),

    provider_name VARCHAR(80) NOT NULL,

    provider_version VARCHAR(30) NOT NULL,

    source_address VARCHAR(255) NOT NULL,

    configuration JSONB NOT NULL DEFAULT '{}'::jsonb,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (project_id, provider_name, provider_version),

    CHECK (jsonb_typeof(configuration) = 'object')
);

-- ---------------------------------------------------------
-- INFRASTRUCTURE RESOURCES
-- ---------------------------------------------------------

CREATE TABLE resources (
    resource_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    environment_id UUID NOT NULL
        REFERENCES environments(environment_id),

    resource_name VARCHAR(150) NOT NULL,

    terraform_address VARCHAR(255) NOT NULL,

    resource_kind resource_type NOT NULL,

    provider_id UUID REFERENCES providers(provider_id),

    configuration JSONB NOT NULL DEFAULT '{}'::jsonb,

    immutable_attributes TEXT[] NOT NULL DEFAULT '{}',

    managed BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (environment_id, terraform_address),

    CHECK (jsonb_typeof(configuration) = 'object'),

    CHECK (cardinality(immutable_attributes) <= 50)
);

CREATE INDEX idx_resources_environment
    ON resources(environment_id, resource_kind);

CREATE INDEX idx_resources_configuration
    ON resources USING GIN(configuration);

-- ---------------------------------------------------------
-- RESOURCE DEPENDENCIES
-- ---------------------------------------------------------

CREATE TABLE resource_dependencies (
    environment_id UUID NOT NULL
        REFERENCES environments(environment_id),

    resource_id UUID NOT NULL
        REFERENCES resources(resource_id) ON DELETE CASCADE,

    depends_on_resource_id UUID NOT NULL
        REFERENCES resources(resource_id) ON DELETE CASCADE,

    PRIMARY KEY (resource_id, depends_on_resource_id),

    CHECK (resource_id <> depends_on_resource_id)
);

CREATE INDEX idx_dependencies_target
    ON resource_dependencies(depends_on_resource_id);

-- ---------------------------------------------------------
-- TERRAFORM STATE
-- ---------------------------------------------------------

CREATE TABLE infrastructure_states (
    state_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    environment_id UUID NOT NULL UNIQUE
        REFERENCES environments(environment_id),

    serial_number BIGINT NOT NULL DEFAULT 0,

    lineage UUID NOT NULL DEFAULT gen_random_uuid(),

    state_document JSONB NOT NULL DEFAULT '{}'::jsonb,

    state_checksum VARCHAR(64),

    updated_by UUID REFERENCES users(user_id),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (serial_number >= 0),

    CHECK (jsonb_typeof(state_document) = 'object')
);

CREATE TABLE state_resources (
    state_resource_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    state_id UUID NOT NULL
        REFERENCES infrastructure_states(state_id)
        ON DELETE CASCADE,

    resource_id UUID NOT NULL REFERENCES resources(resource_id),

    provider_resource_id VARCHAR(255),

    attributes JSONB NOT NULL DEFAULT '{}'::jsonb,

    last_observed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (state_id, resource_id),

    CHECK (jsonb_typeof(attributes) = 'object')
);

CREATE INDEX idx_state_resources_state
    ON state_resources(state_id);

-- ---------------------------------------------------------
-- BRANCH / CONFIGURATION DEPLOYMENT PLANS
-- ---------------------------------------------------------

CREATE TABLE infrastructure_plans (
    plan_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    project_id UUID NOT NULL REFERENCES projects(project_id),

    environment_id UUID NOT NULL
        REFERENCES environments(environment_id),

    configuration_id UUID NOT NULL
        REFERENCES configurations(configuration_id),

    created_by UUID NOT NULL REFERENCES users(user_id),

    status plan_status NOT NULL DEFAULT 'created',

    source_branch VARCHAR(200) NOT NULL,

    state_serial_at_plan BIGINT NOT NULL,

    plan_checksum VARCHAR(64) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CHECK (state_serial_at_plan >= 0),

    CHECK (
        completed_at IS NULL OR completed_at >= created_at
    )
);

CREATE INDEX idx_plans_environment_status
    ON infrastructure_plans(environment_id, status, created_at DESC);

CREATE INDEX idx_plans_project_created
    ON infrastructure_plans(project_id, created_at DESC);

-- ---------------------------------------------------------
-- PLANNED RESOURCE CHANGES
-- ---------------------------------------------------------

CREATE TABLE planned_changes (
    change_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    plan_id UUID NOT NULL
        REFERENCES infrastructure_plans(plan_id)
        ON DELETE CASCADE,

    resource_id UUID NOT NULL REFERENCES resources(resource_id),

    action change_action NOT NULL,

    before_attributes JSONB,
    after_attributes JSONB,

    replacement_required BOOLEAN NOT NULL DEFAULT FALSE,

    reason TEXT NOT NULL,

    UNIQUE (plan_id, resource_id),

    CHECK (
        (action = 'create' AND before_attributes IS NULL
            AND after_attributes IS NOT NULL)
        OR
        (action = 'delete' AND before_attributes IS NOT NULL
            AND after_attributes IS NULL)
        OR
        (action IN ('update', 'replace')
            AND before_attributes IS NOT NULL
            AND after_attributes IS NOT NULL)
        OR
        (action = 'no_op')
    )
);

CREATE INDEX idx_planned_changes_action
    ON planned_changes(plan_id, action);

-- ---------------------------------------------------------
-- APPROVAL REQUIREMENTS
-- ---------------------------------------------------------

CREATE TABLE approval_requirements (
    requirement_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    project_id UUID NOT NULL REFERENCES projects(project_id),

    environment_name environment_type NOT NULL,

    minimum_approvals INTEGER NOT NULL DEFAULT 1,

    require_distinct_approvers BOOLEAN NOT NULL DEFAULT TRUE,

    require_security_approval BOOLEAN NOT NULL DEFAULT FALSE,

    require_platform_admin BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (project_id, environment_name),

    CHECK (minimum_approvals BETWEEN 1 AND 20)
);

-- ---------------------------------------------------------
-- DEPLOYMENT APPROVALS
-- ---------------------------------------------------------

CREATE TABLE deployment_approvals (
    approval_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    plan_id UUID NOT NULL
        REFERENCES infrastructure_plans(plan_id)
        ON DELETE CASCADE,

    reviewer_id UUID NOT NULL REFERENCES users(user_id),

    status approval_status NOT NULL DEFAULT 'pending',

    comments TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    decided_at TIMESTAMPTZ,

    UNIQUE (plan_id, reviewer_id),

    CHECK (
        decided_at IS NULL OR decided_at >= created_at
    )
);

CREATE INDEX idx_approvals_plan_status
    ON deployment_approvals(plan_id, status);

-- ---------------------------------------------------------
-- GOVERNANCE POLICIES
-- ---------------------------------------------------------

CREATE TABLE governance_policies (
    policy_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    project_id UUID NOT NULL REFERENCES projects(project_id),

    policy_name VARCHAR(150) NOT NULL,

    policy_type VARCHAR(50) NOT NULL CHECK (
        policy_type IN (
            'encryption',
            'region',
            'public_access',
            'resource_limit',
            'tagging',
            'cost_limit'
        )
    ),

    policy_definition JSONB NOT NULL,

    mandatory BOOLEAN NOT NULL DEFAULT TRUE,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (project_id, policy_name),

    CHECK (jsonb_typeof(policy_definition) = 'object')
);

-- ---------------------------------------------------------
-- POLICY EVALUATION RESULTS
-- ---------------------------------------------------------

CREATE TABLE policy_evaluations (
    evaluation_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    plan_id UUID NOT NULL
        REFERENCES infrastructure_plans(plan_id)
        ON DELETE CASCADE,

    policy_id UUID NOT NULL REFERENCES governance_policies(policy_id),

    passed BOOLEAN NOT NULL,

    violations JSONB NOT NULL DEFAULT '[]'::jsonb,

    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (plan_id, policy_id),

    CHECK (jsonb_typeof(violations) = 'array')
);

-- ---------------------------------------------------------
-- STATUS CHECKS
-- ---------------------------------------------------------

CREATE TABLE infrastructure_checks (
    check_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    plan_id UUID NOT NULL
        REFERENCES infrastructure_plans(plan_id)
        ON DELETE CASCADE,

    check_name VARCHAR(120) NOT NULL,

    passed BOOLEAN NOT NULL,

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (plan_id, check_name),

    CHECK (jsonb_typeof(details) = 'object')
);

-- ---------------------------------------------------------
-- DEPLOYMENT EXECUTION HISTORY
-- ---------------------------------------------------------

CREATE TABLE deployment_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    plan_id UUID NOT NULL
        REFERENCES infrastructure_plans(plan_id),

    event_type VARCHAR(50) NOT NULL CHECK (
        event_type IN (
            'plan_created',
            'validation_passed',
            'validation_failed',
            'approved',
            'rejected',
            'apply_started',
            'resource_created',
            'resource_updated',
            'resource_deleted',
            'apply_completed',
            'apply_failed',
            'drift_detected'
        )
    ),

    event_details JSONB NOT NULL DEFAULT '{}'::jsonb,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (jsonb_typeof(event_details) = 'object')
);

CREATE INDEX idx_deployment_events_plan
    ON deployment_events(plan_id, created_at);

-- ---------------------------------------------------------
-- DRIFT DETECTION RECORDS
-- ---------------------------------------------------------

CREATE TABLE drift_records (
    drift_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    state_resource_id UUID NOT NULL
        REFERENCES state_resources(state_resource_id),

    status drift_status NOT NULL,

    expected_attributes JSONB,

    actual_attributes JSONB,

    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    resolved_at TIMESTAMPTZ,

    CHECK (
        resolved_at IS NULL OR resolved_at >= detected_at
    )
);

CREATE INDEX idx_drift_status
    ON drift_records(status, detected_at DESC);

-- ---------------------------------------------------------
-- AUTOMATIC PLAN AUDIT
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION audit_plan_creation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO deployment_events (
        plan_id,
        event_type,
        event_details
    )
    VALUES (
        NEW.plan_id,
        'plan_created',
        jsonb_build_object(
            'environment_id', NEW.environment_id,
            'configuration_id', NEW.configuration_id,
            'source_branch', NEW.source_branch,
            'state_serial', NEW.state_serial_at_plan
        )
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_audit_plan_creation
AFTER INSERT ON infrastructure_plans
FOR EACH ROW
EXECUTE FUNCTION audit_plan_creation();

-- ---------------------------------------------------------
-- APPROVAL ELIGIBILITY FUNCTION
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION check_approval_eligibility(
    p_plan_id UUID
)
RETURNS TABLE (
    eligible BOOLEAN,
    approval_count BIGINT,
    required_count INTEGER,
    reason TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_project UUID;
    v_environment environment_type;
    v_required INTEGER;
    v_security_required BOOLEAN;
    v_admin_required BOOLEAN;
    v_approved BIGINT;
    v_security_approved BOOLEAN;
    v_admin_approved BOOLEAN;
BEGIN
    SELECT
        p.project_id,
        e.environment_name
    INTO
        v_project,
        v_environment
    FROM infrastructure_plans p
    JOIN environments e
        ON e.environment_id = p.environment_id
    WHERE p.plan_id = p_plan_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown plan: %', p_plan_id;
    END IF;

    SELECT
        minimum_approvals,
        require_security_approval,
        require_platform_admin
    INTO
        v_required,
        v_security_required,
        v_admin_required
    FROM approval_requirements
    WHERE project_id = v_project
      AND environment_name = v_environment;

    IF NOT FOUND THEN
        v_required := 1;
        v_security_required := FALSE;
        v_admin_required := FALSE;
    END IF;

    SELECT COUNT(*)
    INTO v_approved
    FROM deployment_approvals a
    JOIN users u ON u.user_id = a.reviewer_id
    WHERE a.plan_id = p_plan_id
      AND a.status = 'approved'
      AND u.active = TRUE
      AND u.role IN (
          'approver',
          'security_admin',
          'platform_admin'
      );

    SELECT EXISTS (
        SELECT 1
        FROM deployment_approvals a
        JOIN users u ON u.user_id = a.reviewer_id
        WHERE a.plan_id = p_plan_id
          AND a.status = 'approved'
          AND u.active = TRUE
          AND u.role = 'security_admin'
    )
    INTO v_security_approved;

    SELECT EXISTS (
        SELECT 1
        FROM deployment_approvals a
        JOIN users u ON u.user_id = a.reviewer_id
        WHERE a.plan_id = p_plan_id
          AND a.status = 'approved'
          AND u.active = TRUE
          AND u.role = 'platform_admin'
    )
    INTO v_admin_approved;

    eligible :=
        v_approved >= v_required
        AND (
            NOT v_security_required OR v_security_approved
        )
        AND (
            NOT v_admin_required OR v_admin_approved
        );

    approval_count := v_approved;
    required_count := v_required;

    reason := CASE
        WHEN v_approved < v_required
            THEN 'Required approval count not reached'
        WHEN v_security_required AND NOT v_security_approved
            THEN 'Security approval required'
        WHEN v_admin_required AND NOT v_admin_approved
            THEN 'Platform administrator approval required'
        ELSE 'Approval requirements satisfied'
    END;

    RETURN NEXT;
END;
$$;

-- ---------------------------------------------------------
-- POLICY EVALUATION FUNCTION
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_plan_policies(
    p_plan_id UUID
)
RETURNS TABLE (
    policy_name TEXT,
    passed BOOLEAN,
    violation_count INTEGER
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_project UUID;
BEGIN
    SELECT project_id
    INTO v_project
    FROM infrastructure_plans
    WHERE plan_id = p_plan_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown infrastructure plan';
    END IF;

    RETURN QUERY
    SELECT
        gp.policy_name::TEXT,
        CASE
            WHEN gp.policy_type = 'encryption'
                THEN NOT EXISTS (
                    SELECT 1
                    FROM planned_changes pc
                    JOIN resources r
                        ON r.resource_id = pc.resource_id
                    WHERE pc.plan_id = p_plan_id
                      AND pc.action <> 'delete'
                      AND r.resource_kind IN ('database', 'storage')
                      AND pc.after_attributes->>'encryption'
                          IS DISTINCT FROM 'true'
                )

            WHEN gp.policy_type = 'public_access'
                THEN NOT EXISTS (
                    SELECT 1
                    FROM planned_changes pc
                    JOIN resources r
                        ON r.resource_id = pc.resource_id
                    WHERE pc.plan_id = p_plan_id
                      AND pc.action <> 'delete'
                      AND r.resource_kind = 'storage'
                      AND pc.after_attributes->>'public_access'
                          = 'true'
                )

            ELSE TRUE
        END AS passed,

        CASE
            WHEN gp.policy_type = 'encryption'
                THEN (
                    SELECT COUNT(*)::INTEGER
                    FROM planned_changes pc
                    JOIN resources r
                        ON r.resource_id = pc.resource_id
                    WHERE pc.plan_id = p_plan_id
                      AND pc.action <> 'delete'
                      AND r.resource_kind IN ('database', 'storage')
                      AND pc.after_attributes->>'encryption'
                          IS DISTINCT FROM 'true'
                )

            WHEN gp.policy_type = 'public_access'
                THEN (
                    SELECT COUNT(*)::INTEGER
                    FROM planned_changes pc
                    JOIN resources r
                        ON r.resource_id = pc.resource_id
                    WHERE pc.plan_id = p_plan_id
                      AND pc.action <> 'delete'
                      AND r.resource_kind = 'storage'
                      AND pc.after_attributes->>'public_access'
                          = 'true'
                )

            ELSE 0
        END AS violation_count

    FROM governance_policies gp
    WHERE gp.project_id = v_project
      AND gp.enabled = TRUE;
END;
$$;

-- ---------------------------------------------------------
-- PLAN VALIDATION FUNCTION
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_infrastructure_plan(
    p_plan_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_environment UUID;
    v_serial BIGINT;
    v_current_serial BIGINT;
    v_failed_checks INTEGER;
    v_failed_policies INTEGER;
BEGIN
    SELECT environment_id, state_serial_at_plan
    INTO v_environment, v_serial
    FROM infrastructure_plans
    WHERE plan_id = p_plan_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown plan';
    END IF;

    SELECT serial_number
    INTO v_current_serial
    FROM infrastructure_states
    WHERE environment_id = v_environment;

    IF v_current_serial IS NOT NULL
       AND v_current_serial <> v_serial THEN
        RAISE EXCEPTION
            'Stale plan: state serial changed from % to %',
            v_serial,
            v_current_serial;
    END IF;

    SELECT COUNT(*)
    INTO v_failed_checks
    FROM infrastructure_checks
    WHERE plan_id = p_plan_id
      AND passed = FALSE;

    IF v_failed_checks > 0 THEN
        RAISE EXCEPTION 'Infrastructure status checks failed';
    END IF;

    SELECT COUNT(*)
    INTO v_failed_policies
    FROM evaluate_plan_policies(p_plan_id)
    WHERE passed = FALSE;

    IF v_failed_policies > 0 THEN
        RAISE EXCEPTION 'Infrastructure governance policy failed';
    END IF;

    UPDATE infrastructure_plans
    SET status = 'validated'
    WHERE plan_id = p_plan_id
      AND status IN ('created', 'validated');

    INSERT INTO deployment_events (
        plan_id,
        event_type,
        event_details
    )
    VALUES (
        p_plan_id,
        'validation_passed',
        '{"result":"passed"}'::jsonb
    );

    RETURN TRUE;
END;
$$;

-- ---------------------------------------------------------
-- DEPLOYMENT ELIGIBILITY VIEW
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW deployment_eligibility AS
SELECT
    p.plan_id,
    p.project_id,
    p.environment_id,
    p.status,

    COALESCE(approval.eligible, FALSE) AS approvals_satisfied,

    COALESCE(approval.approval_count, 0) AS approval_count,

    COALESCE(approval.required_count, 1) AS required_count,

    approval.reason AS approval_reason,

    COALESCE(checks.failed_checks, 0) AS failed_checks,

    COALESCE(policies.failed_policies, 0) AS failed_policies,

    (
        p.status IN ('validated', 'approved')
        AND COALESCE(approval.eligible, FALSE)
        AND COALESCE(checks.failed_checks, 0) = 0
        AND COALESCE(policies.failed_policies, 0) = 0
    ) AS merge_or_apply_eligible

FROM infrastructure_plans p

LEFT JOIN LATERAL (
    SELECT *
    FROM check_approval_eligibility(p.plan_id)
) approval ON TRUE

LEFT JOIN LATERAL (
    SELECT COUNT(*) AS failed_checks
    FROM infrastructure_checks c
    WHERE c.plan_id = p.plan_id
      AND c.passed = FALSE
) checks ON TRUE

LEFT JOIN LATERAL (
    SELECT COUNT(*) AS failed_policies
    FROM evaluate_plan_policies(p.plan_id) e
    WHERE e.passed = FALSE
) policies ON TRUE;

-- ---------------------------------------------------------
-- REPORTING VIEW
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW infrastructure_inventory AS
SELECT
    o.organization_name,
    p.project_name,
    e.environment_name,
    e.cloud_provider,
    e.cloud_region,
    r.resource_name,
    r.terraform_address,
    r.resource_kind,
    r.managed,
    r.created_at

FROM resources r

JOIN environments e
    ON e.environment_id = r.environment_id

JOIN projects p
    ON p.project_id = e.project_id

JOIN organizations o
    ON o.organization_id = p.organization_id;

-- ---------------------------------------------------------
-- INFRASTRUCTURE CHANGE AGGREGATION
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW infrastructure_change_report AS
SELECT
    p.plan_id,
    p.status,

    COUNT(pc.change_id) AS total_changes,

    COUNT(*) FILTER (
        WHERE pc.action = 'create'
    ) AS resources_created,

    COUNT(*) FILTER (
        WHERE pc.action = 'update'
    ) AS resources_updated,

    COUNT(*) FILTER (
        WHERE pc.action = 'replace'
    ) AS resources_replaced,

    COUNT(*) FILTER (
        WHERE pc.action = 'delete'
    ) AS resources_deleted,

    COUNT(*) FILTER (
        WHERE pc.action = 'no_op'
    ) AS unchanged_resources

FROM infrastructure_plans p

LEFT JOIN planned_changes pc
    ON pc.plan_id = p.plan_id

GROUP BY p.plan_id, p.status;

-- ---------------------------------------------------------
-- SAMPLE ORGANIZATION AND USERS
-- ---------------------------------------------------------

INSERT INTO organizations (
    organization_name
)
VALUES (
    'Enterprise Infrastructure Group'
);

INSERT INTO users (
    organization_id,
    email,
    display_name,
    role
)
SELECT
    organization_id,
    'developer@example.com',
    'Infrastructure Developer',
    'developer'
FROM organizations
WHERE organization_name = 'Enterprise Infrastructure Group';

INSERT INTO users (
    organization_id,
    email,
    display_name,
    role
)
SELECT
    organization_id,
    'approver@example.com',
    'Production Approver',
    'approver'
FROM organizations
WHERE organization_name = 'Enterprise Infrastructure Group';

INSERT INTO users (
    organization_id,
    email,
    display_name,
    role
)
SELECT
    organization_id,
    'security@example.com',
    'Security Administrator',
    'security_admin'
FROM organizations
WHERE organization_name = 'Enterprise Infrastructure Group';

INSERT INTO users (
    organization_id,
    email,
    display_name,
    role
)
SELECT
    organization_id,
    'platform@example.com',
    'Platform Administrator',
    'platform_admin'
FROM organizations
WHERE organization_name = 'Enterprise Infrastructure Group';

-- ---------------------------------------------------------
-- SAMPLE PROJECT
-- ---------------------------------------------------------

INSERT INTO projects (
    organization_id,
    project_name,
    description,
    repository_url,
    terraform_version,
    created_by
)
SELECT
    o.organization_id,
    'production-platform',
    'Declarative cloud infrastructure management',
    'https://github.com/example/production-platform',
    '1.10.5',
    u.user_id

FROM organizations o

JOIN users u
    ON u.organization_id = o.organization_id

WHERE o.organization_name = 'Enterprise Infrastructure Group'
  AND u.email = 'developer@example.com';

-- ---------------------------------------------------------
-- SAMPLE ENVIRONMENTS
-- ---------------------------------------------------------

INSERT INTO environments (
    project_id,
    environment_name,
    cloud_provider,
    cloud_region,
    state_backend,
    state_locking_enabled
)
SELECT
    project_id,
    'development',
    'aws',
    'ap-south-1',
    's3',
    TRUE
FROM projects
WHERE project_name = 'production-platform';

INSERT INTO environments (
    project_id,
    environment_name,
    cloud_provider,
    cloud_region,
    state_backend,
    state_locking_enabled
)
SELECT
    project_id,
    'production',
    'aws',
    'ap-south-1',
    's3',
    TRUE
FROM projects
WHERE project_name = 'production-platform';

-- ---------------------------------------------------------
-- SAMPLE PROVIDER
-- ---------------------------------------------------------

INSERT INTO providers (
    project_id,
    provider_name,
    provider_version,
    source_address,
    configuration
)
SELECT
    project_id,
    'aws',
    '5.80.0',
    'registry.terraform.io/hashicorp/aws',
    '{"region":"ap-south-1"}'::jsonb
FROM projects
WHERE project_name = 'production-platform';

-- ---------------------------------------------------------
-- SAMPLE TERRAFORM CONFIGURATION
-- ---------------------------------------------------------

INSERT INTO configurations (
    project_id,
    revision,
    source_commit,
    configuration_hash,
    configuration_path,
    variables_schema,
    created_by
)
SELECT
    p.project_id,
    1,
    repeat('a', 40),
    repeat('b', 64),
    'environments/production',
    '{
        "region": "ap-south-1",
        "instance_type": "t3.medium"
    }'::jsonb,
    u.user_id

FROM projects p

JOIN users u
    ON u.organization_id = p.organization_id

WHERE p.project_name = 'production-platform'
  AND u.email = 'developer@example.com';

-- ---------------------------------------------------------
-- SAMPLE INFRASTRUCTURE RESOURCES
-- ---------------------------------------------------------

INSERT INTO resources (
    environment_id,
    resource_name,
    terraform_address,
    resource_kind,
    provider_id,
    configuration,
    immutable_attributes
)
SELECT
    e.environment_id,
    sample.resource_name,
    sample.terraform_address,
    sample.resource_kind,
    pr.provider_id,
    sample.configuration,
    sample.immutable_attributes

FROM environments e

JOIN projects p
    ON p.project_id = e.project_id

JOIN providers pr
    ON pr.project_id = p.project_id

CROSS JOIN (
    VALUES
    (
        'production_network',
        'aws_vpc.production',
        'network'::resource_type,
        '{"cidr":"10.0.0.0/16","region":"ap-south-1"}'::jsonb,
        ARRAY['cidr']::TEXT[]
    ),
    (
        'application_security',
        'aws_security_group.application',
        'security_group'::resource_type,
        '{"https_port":443,"restricted_ssh":true}'::jsonb,
        ARRAY[]::TEXT[]
    ),
    (
        'application_server',
        'aws_instance.application',
        'compute'::resource_type,
        '{"instance_type":"t3.medium","region":"ap-south-1","monitoring":true}'::jsonb,
        ARRAY['ami']::TEXT[]
    ),
    (
        'application_database',
        'aws_db_instance.application',
        'database'::resource_type,
        '{"engine":"postgres","encryption":true,"storage_gb":100}'::jsonb,
        ARRAY[]::TEXT[]
    ),
    (
        'backup_storage',
        'aws_s3_bucket.backup',
        'storage'::resource_type,
        '{"encryption":true,"public_access":false,"versioning":true}'::jsonb,
        ARRAY[]::TEXT[]
    )
) AS sample(
    resource_name,
    terraform_address,
    resource_kind,
    configuration,
    immutable_attributes
)

WHERE p.project_name = 'production-platform'
  AND e.environment_name = 'production'
  AND pr.provider_name = 'aws';

-- ---------------------------------------------------------
-- SAMPLE RESOURCE DEPENDENCIES
-- ---------------------------------------------------------

INSERT INTO resource_dependencies (
    environment_id,
    resource_id,
    depends_on_resource_id
)
SELECT
    dependent.environment_id,
    dependent.resource_id,
    dependency.resource_id

FROM resources dependent

JOIN resources dependency
    ON dependency.environment_id = dependent.environment_id

WHERE
    (
        dependent.resource_name = 'application_security'
        AND dependency.resource_name = 'production_network'
    )
    OR
    (
        dependent.resource_name = 'application_server'
        AND dependency.resource_name IN (
            'production_network',
            'application_security'
        )
    )
    OR
    (
        dependent.resource_name = 'application_database'
        AND dependency.resource_name = 'production_network'
    );

-- ---------------------------------------------------------
-- INITIAL STATE
-- ---------------------------------------------------------

INSERT INTO infrastructure_states (
    environment_id,
    serial_number,
    state_document
)
SELECT
    environment_id,
    0,
    '{"resources":[]}'::jsonb
FROM environments
WHERE environment_name = 'production';

-- ---------------------------------------------------------
-- APPROVAL REQUIREMENTS
-- ---------------------------------------------------------

INSERT INTO approval_requirements (
    project_id,
    environment_name,
    minimum_approvals,
    require_distinct_approvers,
    require_security_approval,
    require_platform_admin
)
SELECT
    project_id,
    'production',
    2,
    TRUE,
    TRUE,
    FALSE
FROM projects
WHERE project_name = 'production-platform';

-- ---------------------------------------------------------
-- GOVERNANCE POLICIES
-- ---------------------------------------------------------

INSERT INTO governance_policies (
    project_id,
    policy_name,
    policy_type,
    policy_definition,
    mandatory
)
SELECT
    project_id,
    'Mandatory Encryption',
    'encryption',
    '{"required":true}'::jsonb,
    TRUE
FROM projects
WHERE project_name = 'production-platform';

INSERT INTO governance_policies (
    project_id,
    policy_name,
    policy_type,
    policy_definition,
    mandatory
)
SELECT
    project_id,
    'No Public Storage',
    'public_access',
    '{"public_access":false}'::jsonb,
    TRUE
FROM projects
WHERE project_name = 'production-platform';

-- ---------------------------------------------------------
-- SAMPLE INFRASTRUCTURE PLAN
-- ---------------------------------------------------------

INSERT INTO infrastructure_plans (
    project_id,
    environment_id,
    configuration_id,
    created_by,
    source_branch,
    state_serial_at_plan,
    plan_checksum
)
SELECT
    p.project_id,
    e.environment_id,
    c.configuration_id,
    u.user_id,
    'main',
    0,
    repeat('c', 64)

FROM projects p

JOIN environments e
    ON e.project_id = p.project_id

JOIN configurations c
    ON c.project_id = p.project_id

JOIN users u
    ON u.organization_id = p.organization_id

WHERE p.project_name = 'production-platform'
  AND e.environment_name = 'production'
  AND c.revision = 1
  AND u.email = 'developer@example.com';

-- ---------------------------------------------------------
-- SAMPLE PLANNED CHANGES
-- ---------------------------------------------------------

INSERT INTO planned_changes (
    plan_id,
    resource_id,
    action,
    before_attributes,
    after_attributes,
    reason
)
SELECT
    p.plan_id,
    r.resource_id,
    'create',
    NULL,
    r.configuration,
    'Initial infrastructure provisioning'

FROM infrastructure_plans p

JOIN resources r
    ON r.environment_id = p.environment_id

WHERE p.source_branch = 'main';

-- ---------------------------------------------------------
-- SAMPLE APPROVAL DECISIONS
-- ---------------------------------------------------------

INSERT INTO deployment_approvals (
    plan_id,
    reviewer_id,
    status,
    comments,
    decided_at
)
SELECT
    p.plan_id,
    u.user_id,
    'approved',
    'Infrastructure configuration reviewed.',
    NOW()

FROM infrastructure_plans p

JOIN users u
    ON u.email = 'approver@example.com';

INSERT INTO deployment_approvals (
    plan_id,
    reviewer_id,
    status,
    comments,
    decided_at
)
SELECT
    p.plan_id,
    u.user_id,
    'approved',
    'Security controls reviewed.',
    NOW()

FROM infrastructure_plans p

JOIN users u
    ON u.email = 'security@example.com';

-- ---------------------------------------------------------
-- SAMPLE AUTOMATED CHECKS
-- ---------------------------------------------------------

INSERT INTO infrastructure_checks (
    plan_id,
    check_name,
    passed,
    details
)
SELECT
    plan_id,
    'terraform_validate',
    TRUE,
    '{"result":"valid"}'::jsonb
FROM infrastructure_plans;

INSERT INTO infrastructure_checks (
    plan_id,
    check_name,
    passed,
    details
)
SELECT
    plan_id,
    'terraform_fmt',
    TRUE,
    '{"result":"formatted"}'::jsonb
FROM infrastructure_plans;

INSERT INTO infrastructure_checks (
    plan_id,
    check_name,
    passed,
    details
)
SELECT
    plan_id,
    'security_scan',
    TRUE,
    '{"result":"no_critical_findings"}'::jsonb
FROM infrastructure_plans;

-- ---------------------------------------------------------
-- SAMPLE POLICY EVALUATION
-- ---------------------------------------------------------

INSERT INTO policy_evaluations (
    plan_id,
    policy_id,
    passed,
    violations
)
SELECT
    p.plan_id,
    gp.policy_id,
    result.passed,
    CASE
        WHEN result.passed THEN '[]'::jsonb
        ELSE jsonb_build_array(
            'Infrastructure policy violation'
        )
    END

FROM infrastructure_plans p

JOIN governance_policies gp
    ON gp.project_id = p.project_id

CROSS JOIN LATERAL (
    SELECT CASE
        WHEN gp.policy_type = 'encryption'
            THEN NOT EXISTS (
                SELECT 1
                FROM planned_changes pc
                JOIN resources r
                    ON r.resource_id = pc.resource_id
                WHERE pc.plan_id = p.plan_id
                  AND pc.action <> 'delete'
                  AND r.resource_kind IN ('database', 'storage')
                  AND pc.after_attributes->>'encryption'
                      IS DISTINCT FROM 'true'
            )

        WHEN gp.policy_type = 'public_access'
            THEN NOT EXISTS (
                SELECT 1
                FROM planned_changes pc
                JOIN resources r
                    ON r.resource_id = pc.resource_id
                WHERE pc.plan_id = p.plan_id
                  AND pc.action <> 'delete'
                  AND r.resource_kind = 'storage'
                  AND pc.after_attributes->>'public_access'
                      = 'true'
            )

        ELSE TRUE
    END AS passed
) result;

-- ---------------------------------------------------------
-- SAMPLE DEPLOYMENT APPROVAL EVENT
-- ---------------------------------------------------------

INSERT INTO deployment_events (
    plan_id,
    event_type,
    event_details
)
SELECT
    plan_id,
    'approved',
    '{"approvals":"satisfied"}'::jsonb
FROM infrastructure_plans;

-- ---------------------------------------------------------
-- VALIDATION QUERIES
-- ---------------------------------------------------------

-- 1. Retrieve infrastructure inventory.
SELECT *
FROM infrastructure_inventory
ORDER BY environment_name, resource_kind, resource_name;

-- 2. Retrieve resource dependency relationships.
SELECT
    dependent.resource_name AS resource,
    dependency.resource_name AS depends_on
FROM resource_dependencies d
JOIN resources dependent
    ON dependent.resource_id = d.resource_id
JOIN resources dependency
    ON dependency.resource_id = d.depends_on_resource_id
ORDER BY dependent.resource_name;

-- 3. Retrieve planned changes.
SELECT
    p.plan_id,
    r.resource_name,
    r.terraform_address,
    pc.action,
    pc.reason
FROM planned_changes pc
JOIN infrastructure_plans p
    ON p.plan_id = pc.plan_id
JOIN resources r
    ON r.resource_id = pc.resource_id
ORDER BY r.resource_name;

-- 4. Aggregate infrastructure changes.
SELECT *
FROM infrastructure_change_report;

-- 5. Evaluate deployment approval eligibility.
SELECT *
FROM deployment_eligibility;

-- 6. Retrieve governance policy evaluation.
SELECT
    policy_name,
    passed,
    violation_count
FROM infrastructure_plans p
CROSS JOIN LATERAL evaluate_plan_policies(p.plan_id);

-- 7. Retrieve failed automated checks.
SELECT
    p.plan_id,
    c.check_name,
    c.details
FROM infrastructure_checks c
JOIN infrastructure_plans p
    ON p.plan_id = c.plan_id
WHERE c.passed = FALSE;

-- 8. Identify stale plans.
SELECT
    p.plan_id,
    p.state_serial_at_plan,
    s.serial_number AS current_state_serial
FROM infrastructure_plans p
JOIN infrastructure_states s
    ON s.environment_id = p.environment_id
WHERE p.state_serial_at_plan <> s.serial_number;

-- ---------------------------------------------------------
-- TRANSACTIONAL VALIDATION
-- ---------------------------------------------------------

-- This transaction validates the sample plan without invoking
-- a real cloud provider or modifying infrastructure.

SAVEPOINT before_plan_validation;

SELECT validate_infrastructure_plan(plan_id)
FROM infrastructure_plans
WHERE source_branch = 'main';

-- Roll back the demonstration validation status.
ROLLBACK TO SAVEPOINT before_plan_validation;

COMMIT;

-- ---------------------------------------------------------
-- FINAL REPORT
-- ---------------------------------------------------------

SELECT
    p.project_name,
    e.environment_name,
    p.terraform_version,
    s.serial_number,
    COUNT(DISTINCT r.resource_id) AS managed_resources,
    COUNT(DISTINCT ip.plan_id) AS recorded_plans

FROM projects p

JOIN environments e
    ON e.project_id = p.project_id

LEFT JOIN infrastructure_states s
    ON s.environment_id = e.environment_id

LEFT JOIN resources r
    ON r.environment_id = e.environment_id

LEFT JOIN infrastructure_plans ip
    ON ip.environment_id = e.environment_id

GROUP BY
    p.project_name,
    e.environment_name,
    p.terraform_version,
    s.serial_number

ORDER BY p.project_name, e.environment_name;
