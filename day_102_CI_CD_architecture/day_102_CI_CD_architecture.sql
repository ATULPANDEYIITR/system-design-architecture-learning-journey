/*
    CI/CD ARCHITECTURE
    Build, Test, Security, Packaging, Deployment and Release Governance

    PostgreSQL 15+

    Includes:
      - Repository and branch management
      - Commits and source changes
      - Pull Requests
      - Pipeline definitions and executions
      - DAG jobs and dependencies
      - Build artifacts and checksums
      - Test results
      - Security findings
      - Reviewers and review decisions
      - Approval requirements
      - Protected branches
      - Deployment environments
      - Release approvals
      - Deployment history
      - Audit logging
      - Merge and deployment eligibility

    Run using:
      psql -v ON_ERROR_STOP=1 -d your_database -f cicd.sql

    The script is designed for an isolated learning database.
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS cicd;

SET search_path TO cicd, public;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- =========================================================
-- ENUM TYPES
-- =========================================================

CREATE TYPE branch_status AS ENUM (
    'ACTIVE', 'ARCHIVED', 'DELETED'
);

CREATE TYPE pr_status AS ENUM (
    'DRAFT', 'OPEN', 'CLOSED', 'MERGED'
);

CREATE TYPE review_decision AS ENUM (
    'APPROVED', 'CHANGES_REQUESTED', 'COMMENTED'
);

CREATE TYPE pipeline_status AS ENUM (
    'CREATED', 'QUEUED', 'RUNNING',
    'SUCCESS', 'FAILED', 'CANCELLED'
);

CREATE TYPE job_status AS ENUM (
    'PENDING', 'RUNNING', 'SUCCESS',
    'FAILED', 'SKIPPED', 'CANCELLED'
);

CREATE TYPE check_status AS ENUM (
    'PENDING', 'RUNNING', 'SUCCESS',
    'FAILED', 'CANCELLED'
);

CREATE TYPE deployment_environment AS ENUM (
    'DEVELOPMENT', 'STAGING', 'PRODUCTION'
);

CREATE TYPE deployment_status AS ENUM (
    'REQUESTED', 'APPROVED', 'DEPLOYED',
    'FAILED', 'ROLLED_BACK', 'REJECTED'
);

CREATE TYPE finding_severity AS ENUM (
    'INFO', 'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'
);

-- =========================================================
-- REPOSITORIES AND USERS
-- =========================================================

CREATE TABLE repositories (
    repository_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_name VARCHAR(150) NOT NULL UNIQUE,
    owner_name VARCHAR(150) NOT NULL,
    default_branch VARCHAR(150) NOT NULL DEFAULT 'main',
    visibility VARCHAR(20) NOT NULL DEFAULT 'PRIVATE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_visibility
        CHECK (visibility IN ('PRIVATE', 'PUBLIC', 'INTERNAL'))
);

CREATE TABLE repository_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(100) NOT NULL UNIQUE,
    email VARCHAR(254) NOT NULL UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    is_administrator BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE repository_memberships (
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    user_id BIGINT NOT NULL REFERENCES repository_users(user_id),
    repository_role VARCHAR(30) NOT NULL,
    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (repository_id, user_id),

    CHECK (
        repository_role IN (
            'OWNER', 'MAINTAINER', 'DEVELOPER',
            'REVIEWER', 'READ_ONLY'
        )
    )
);

-- =========================================================
-- BRANCHES AND COMMITS
-- =========================================================

CREATE TABLE branches (
    branch_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    branch_name VARCHAR(255) NOT NULL,
    head_commit_sha VARCHAR(64),
    status branch_status NOT NULL DEFAULT 'ACTIVE',
    protected BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (repository_id, branch_name)
);

CREATE TABLE commits (
    commit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    commit_sha VARCHAR(64) NOT NULL,
    author_id BIGINT NOT NULL REFERENCES repository_users(user_id),
    commit_message TEXT NOT NULL,
    parent_commit_sha VARCHAR(64),
    committed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (repository_id, commit_sha),

    CHECK (commit_sha ~ '^[a-fA-F0-9]{7,64}$'),
    CHECK (LENGTH(TRIM(commit_message)) > 0)
);

CREATE INDEX idx_commits_repository_time
ON commits(repository_id, committed_at DESC);

CREATE TABLE commit_changes (
    change_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    commit_id BIGINT NOT NULL REFERENCES commits(commit_id)
        ON DELETE CASCADE,
    file_path TEXT NOT NULL,
    change_type VARCHAR(20) NOT NULL,
    additions INTEGER NOT NULL DEFAULT 0,
    deletions INTEGER NOT NULL DEFAULT 0,

    CHECK (change_type IN ('ADDED', 'MODIFIED', 'DELETED', 'RENAMED')),
    CHECK (additions >= 0 AND deletions >= 0)
);

-- =========================================================
-- PULL REQUESTS
-- =========================================================

CREATE TABLE pull_requests (
    pr_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    source_branch_id BIGINT NOT NULL REFERENCES branches(branch_id),
    target_branch_id BIGINT NOT NULL REFERENCES branches(branch_id),
    created_by BIGINT NOT NULL REFERENCES repository_users(user_id),
    title VARCHAR(300) NOT NULL,
    description TEXT,
    status pr_status NOT NULL DEFAULT 'OPEN',
    draft BOOLEAN NOT NULL DEFAULT FALSE,
    merge_conflict BOOLEAN NOT NULL DEFAULT FALSE,
    base_synchronized BOOLEAN NOT NULL DEFAULT TRUE,
    conversations_resolved BOOLEAN NOT NULL DEFAULT TRUE,
    merge_strategy VARCHAR(20),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    closed_at TIMESTAMPTZ,
    merged_at TIMESTAMPTZ,

    CHECK (source_branch_id <> target_branch_id),
    CHECK (LENGTH(TRIM(title)) > 0),
    CHECK (
        merge_strategy IS NULL OR
        merge_strategy IN ('MERGE_COMMIT', 'SQUASH', 'REBASE')
    )
);

CREATE INDEX idx_pr_repository_status
ON pull_requests(repository_id, status, created_at DESC);

CREATE INDEX idx_pr_target_status
ON pull_requests(target_branch_id, status);

CREATE TABLE pull_request_commits (
    pr_id BIGINT NOT NULL REFERENCES pull_requests(pr_id)
        ON DELETE CASCADE,
    commit_id BIGINT NOT NULL REFERENCES commits(commit_id),
    sequence_number INTEGER NOT NULL,

    PRIMARY KEY (pr_id, commit_id),
    UNIQUE (pr_id, sequence_number),

    CHECK (sequence_number > 0)
);

-- =========================================================
-- REVIEW AND CONVERSATION MANAGEMENT
-- =========================================================

CREATE TABLE reviews (
    review_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    pr_id BIGINT NOT NULL REFERENCES pull_requests(pr_id)
        ON DELETE CASCADE,
    reviewer_id BIGINT NOT NULL REFERENCES repository_users(user_id),
    decision review_decision NOT NULL,
    eligible_at_submission BOOLEAN NOT NULL DEFAULT TRUE,
    dismissed BOOLEAN NOT NULL DEFAULT FALSE,
    stale BOOLEAN NOT NULL DEFAULT FALSE,
    commit_sha VARCHAR(64) NOT NULL,
    submitted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (pr_id, reviewer_id, commit_sha)
);

CREATE INDEX idx_reviews_pr_decision
ON reviews(pr_id, decision, dismissed, stale);

CREATE TABLE review_comments (
    comment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    review_id BIGINT NOT NULL REFERENCES reviews(review_id)
        ON DELETE CASCADE,
    file_path TEXT NOT NULL,
    line_number INTEGER NOT NULL,
    comment_body TEXT NOT NULL,
    resolved BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (line_number > 0),
    CHECK (LENGTH(TRIM(comment_body)) > 0)
);

CREATE INDEX idx_review_comments_unresolved
ON review_comments(review_id)
WHERE resolved = FALSE;

-- =========================================================
-- PIPELINE DEFINITIONS
-- =========================================================

CREATE TABLE pipeline_definitions (
    definition_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    pipeline_name VARCHAR(150) NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    fail_fast BOOLEAN NOT NULL DEFAULT TRUE,
    max_concurrency INTEGER NOT NULL DEFAULT 4,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (repository_id, pipeline_name, version),

    CHECK (version > 0),
    CHECK (max_concurrency BETWEEN 1 AND 64)
);

CREATE TABLE pipeline_jobs (
    job_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    definition_id BIGINT NOT NULL REFERENCES pipeline_definitions(definition_id)
        ON DELETE CASCADE,
    job_name VARCHAR(150) NOT NULL,
    stage_name VARCHAR(30) NOT NULL,
    sequence_number INTEGER NOT NULL,
    timeout_seconds INTEGER NOT NULL DEFAULT 300,
    retry_limit INTEGER NOT NULL DEFAULT 0,
    required BOOLEAN NOT NULL DEFAULT TRUE,

    UNIQUE (definition_id, job_name),
    UNIQUE (definition_id, sequence_number),

    CHECK (
        stage_name IN (
            'BUILD', 'UNIT_TEST', 'INTEGRATION_TEST',
            'SECURITY', 'PACKAGE', 'DEPLOY'
        )
    ),
    CHECK (sequence_number > 0),
    CHECK (timeout_seconds BETWEEN 1 AND 86400),
    CHECK (retry_limit BETWEEN 0 AND 10)
);

CREATE TABLE job_dependencies (
    job_id BIGINT NOT NULL REFERENCES pipeline_jobs(job_id)
        ON DELETE CASCADE,
    depends_on_job_id BIGINT NOT NULL REFERENCES pipeline_jobs(job_id)
        ON DELETE CASCADE,

    PRIMARY KEY (job_id, depends_on_job_id),

    CHECK (job_id <> depends_on_job_id)
);

-- =========================================================
-- PIPELINE EXECUTIONS
-- =========================================================

CREATE TABLE pipeline_runs (
    run_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    definition_id BIGINT NOT NULL REFERENCES pipeline_definitions(definition_id),
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    pr_id BIGINT REFERENCES pull_requests(pr_id),
    commit_sha VARCHAR(64) NOT NULL,
    branch_name VARCHAR(255) NOT NULL,
    status pipeline_status NOT NULL DEFAULT 'CREATED',
    started_at TIMESTAMPTZ,
    finished_at TIMESTAMPTZ,
    triggered_by BIGINT REFERENCES repository_users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (commit_sha ~ '^[a-fA-F0-9]{7,64}$'),
    CHECK (
        finished_at IS NULL OR
        started_at IS NULL OR
        finished_at >= started_at
    )
);

CREATE INDEX idx_pipeline_runs_repository
ON pipeline_runs(repository_id, created_at DESC);

CREATE INDEX idx_pipeline_runs_status
ON pipeline_runs(status, created_at DESC);

CREATE TABLE job_executions (
    execution_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id BIGINT NOT NULL REFERENCES pipeline_runs(run_id)
        ON DELETE CASCADE,
    job_id BIGINT NOT NULL REFERENCES pipeline_jobs(job_id),
    status job_status NOT NULL DEFAULT 'PENDING',
    attempt_number INTEGER NOT NULL DEFAULT 0,
    started_at TIMESTAMPTZ,
    finished_at TIMESTAMPTZ,
    exit_code INTEGER,
    error_message TEXT,
    log_reference TEXT,

    UNIQUE (run_id, job_id),

    CHECK (attempt_number >= 0),
    CHECK (
        finished_at IS NULL OR
        started_at IS NULL OR
        finished_at >= started_at
    )
);

CREATE INDEX idx_job_executions_run_status
ON job_executions(run_id, status);

-- =========================================================
-- AUTOMATED STATUS CHECKS
-- =========================================================

CREATE TABLE status_check_results (
    check_result_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id BIGINT NOT NULL REFERENCES pipeline_runs(run_id)
        ON DELETE CASCADE,
    pr_id BIGINT REFERENCES pull_requests(pr_id),
    check_name VARCHAR(150) NOT NULL,
    status check_status NOT NULL DEFAULT 'PENDING',
    required BOOLEAN NOT NULL DEFAULT TRUE,
    commit_sha VARCHAR(64) NOT NULL,
    details TEXT,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,

    UNIQUE (run_id, check_name, commit_sha),

    CHECK (commit_sha ~ '^[a-fA-F0-9]{7,64}$')
);

CREATE INDEX idx_status_check_pr
ON status_check_results(pr_id, status)
WHERE pr_id IS NOT NULL;

-- =========================================================
-- TEST RESULTS
-- =========================================================

CREATE TABLE test_results (
    test_result_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    execution_id BIGINT NOT NULL REFERENCES job_executions(execution_id)
        ON DELETE CASCADE,
    test_suite VARCHAR(150) NOT NULL,
    total_tests INTEGER NOT NULL,
    passed_tests INTEGER NOT NULL,
    failed_tests INTEGER NOT NULL,
    skipped_tests INTEGER NOT NULL DEFAULT 0,
    execution_time_ms BIGINT NOT NULL DEFAULT 0,

    CHECK (total_tests >= 0),
    CHECK (passed_tests >= 0),
    CHECK (failed_tests >= 0),
    CHECK (skipped_tests >= 0),
    CHECK (execution_time_ms >= 0),
    CHECK (
        passed_tests + failed_tests + skipped_tests = total_tests
    )
);

-- =========================================================
-- SECURITY FINDINGS
-- =========================================================

CREATE TABLE security_findings (
    finding_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    execution_id BIGINT NOT NULL REFERENCES job_executions(execution_id)
        ON DELETE CASCADE,
    vulnerability_id VARCHAR(150) NOT NULL,
    severity finding_severity NOT NULL,
    component VARCHAR(255) NOT NULL,
    description TEXT NOT NULL,
    remediation_status VARCHAR(20) NOT NULL DEFAULT 'OPEN',
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (
        remediation_status IN ('OPEN', 'FIXED', 'ACCEPTED', 'FALSE_POSITIVE')
    )
);

CREATE INDEX idx_security_blocking_findings
ON security_findings(execution_id, severity)
WHERE remediation_status = 'OPEN'
AND severity IN ('HIGH', 'CRITICAL');

-- =========================================================
-- ARTIFACT MANAGEMENT
-- =========================================================

CREATE TABLE artifacts (
    artifact_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id BIGINT NOT NULL REFERENCES pipeline_runs(run_id),
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    artifact_name VARCHAR(200) NOT NULL,
    artifact_version VARCHAR(100) NOT NULL,
    artifact_type VARCHAR(50) NOT NULL,
    checksum_sha256 VARCHAR(64) NOT NULL,
    storage_uri TEXT NOT NULL,
    provenance_commit VARCHAR(64) NOT NULL,
    verified BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (repository_id, artifact_name, artifact_version),

    CHECK (checksum_sha256 ~ '^[a-fA-F0-9]{64}$'),
    CHECK (provenance_commit ~ '^[a-fA-F0-9]{7,64}$'),
    CHECK (artifact_type IN ('BINARY', 'CONTAINER', 'PACKAGE', 'DOCUMENT'))
);

CREATE INDEX idx_artifacts_run
ON artifacts(run_id, created_at DESC);

-- =========================================================
-- BRANCH PROTECTION
-- =========================================================

CREATE TABLE branch_protection_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    branch_id BIGINT NOT NULL UNIQUE REFERENCES branches(branch_id),
    required_approvals INTEGER NOT NULL DEFAULT 1,
    require_code_owner BOOLEAN NOT NULL DEFAULT FALSE,
    dismiss_stale_approvals BOOLEAN NOT NULL DEFAULT TRUE,
    require_resolved_conversations BOOLEAN NOT NULL DEFAULT TRUE,
    require_linear_history BOOLEAN NOT NULL DEFAULT FALSE,
    require_status_checks BOOLEAN NOT NULL DEFAULT TRUE,
    block_direct_push BOOLEAN NOT NULL DEFAULT TRUE,
    block_force_push BOOLEAN NOT NULL DEFAULT TRUE,
    block_branch_deletion BOOLEAN NOT NULL DEFAULT TRUE,
    allow_administrator_bypass BOOLEAN NOT NULL DEFAULT FALSE,
    allow_authorized_bypass BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (required_approvals BETWEEN 0 AND 20)
);

CREATE TABLE required_branch_checks (
    policy_id BIGINT NOT NULL REFERENCES branch_protection_policies(policy_id)
        ON DELETE CASCADE,
    check_name VARCHAR(150) NOT NULL,

    PRIMARY KEY (policy_id, check_name)
);

CREATE TABLE code_owners (
    policy_id BIGINT NOT NULL REFERENCES branch_protection_policies(policy_id)
        ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES repository_users(user_id),

    PRIMARY KEY (policy_id, user_id)
);

-- =========================================================
-- RELEASE APPROVALS AND DEPLOYMENTS
-- =========================================================

CREATE TABLE deployment_approvals (
    approval_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    artifact_id BIGINT NOT NULL REFERENCES artifacts(artifact_id),
    approver_id BIGINT NOT NULL REFERENCES repository_users(user_id),
    environment deployment_environment NOT NULL,
    approved BOOLEAN NOT NULL,
    comment TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (artifact_id, approver_id, environment)
);

CREATE TABLE deployments (
    deployment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    artifact_id BIGINT NOT NULL REFERENCES artifacts(artifact_id),
    repository_id BIGINT NOT NULL REFERENCES repositories(repository_id),
    environment deployment_environment NOT NULL,
    status deployment_status NOT NULL DEFAULT 'REQUESTED',
    deployed_version VARCHAR(100) NOT NULL,
    commit_sha VARCHAR(64) NOT NULL,
    requested_by BIGINT NOT NULL REFERENCES repository_users(user_id),
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deployed_at TIMESTAMPTZ,
    rollback_of BIGINT REFERENCES deployments(deployment_id),

    CHECK (commit_sha ~ '^[a-fA-F0-9]{7,64}$')
);

CREATE INDEX idx_deployments_environment
ON deployments(environment, requested_at DESC);

-- =========================================================
-- AUDIT LOG
-- =========================================================

CREATE TABLE audit_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    repository_id BIGINT REFERENCES repositories(repository_id),
    actor_id BIGINT REFERENCES repository_users(user_id),
    event_type VARCHAR(100) NOT NULL,
    entity_type VARCHAR(100) NOT NULL,
    entity_id BIGINT,
    details JSONB NOT NULL DEFAULT '{}'::JSONB,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_repository_time
ON audit_events(repository_id, occurred_at DESC);

CREATE INDEX idx_audit_details
ON audit_events USING GIN(details);

-- =========================================================
-- INTEGRITY TRIGGERS
-- =========================================================

CREATE OR REPLACE FUNCTION validate_pull_request_branches()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    source_repository BIGINT;
    target_repository BIGINT;
BEGIN
    SELECT repository_id
    INTO source_repository
    FROM branches
    WHERE branch_id = NEW.source_branch_id
      AND status = 'ACTIVE';

    SELECT repository_id
    INTO target_repository
    FROM branches
    WHERE branch_id = NEW.target_branch_id
      AND status = 'ACTIVE';

    IF source_repository IS NULL OR target_repository IS NULL THEN
        RAISE EXCEPTION 'Both Pull Request branches must be active.';
    END IF;

    IF source_repository <> NEW.repository_id
       OR target_repository <> NEW.repository_id THEN
        RAISE EXCEPTION 'Pull Request branches must belong to its repository.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_pull_request_branches
BEFORE INSERT OR UPDATE OF
    repository_id, source_branch_id, target_branch_id
ON pull_requests
FOR EACH ROW
EXECUTE FUNCTION validate_pull_request_branches();


CREATE OR REPLACE FUNCTION validate_pr_commit_repository()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    pr_repository BIGINT;
    commit_repository BIGINT;
BEGIN
    SELECT repository_id
    INTO pr_repository
    FROM pull_requests
    WHERE pr_id = NEW.pr_id;

    SELECT repository_id
    INTO commit_repository
    FROM commits
    WHERE commit_id = NEW.commit_id;

    IF pr_repository IS DISTINCT FROM commit_repository THEN
        RAISE EXCEPTION 'Commit and Pull Request repositories differ.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_pr_commit_repository
BEFORE INSERT OR UPDATE
ON pull_request_commits
FOR EACH ROW
EXECUTE FUNCTION validate_pr_commit_repository();


CREATE OR REPLACE FUNCTION validate_job_dependency_definition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    first_definition BIGINT;
    second_definition BIGINT;
BEGIN
    SELECT definition_id INTO first_definition
    FROM pipeline_jobs
    WHERE job_id = NEW.job_id;

    SELECT definition_id INTO second_definition
    FROM pipeline_jobs
    WHERE job_id = NEW.depends_on_job_id;

    IF first_definition IS DISTINCT FROM second_definition THEN
        RAISE EXCEPTION 'Job dependencies must belong to one pipeline definition.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_job_dependency
BEFORE INSERT OR UPDATE
ON job_dependencies
FOR EACH ROW
EXECUTE FUNCTION validate_job_dependency_definition();


CREATE OR REPLACE FUNCTION mark_approvals_stale()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.commit_sha IS DISTINCT FROM OLD.commit_sha THEN
        UPDATE reviews
        SET stale = TRUE
        WHERE pr_id = NEW.pr_id
          AND commit_sha <> NEW.commit_sha
          AND dismissed = FALSE;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_mark_stale_reviews
AFTER UPDATE OF commit_sha
ON pull_requests
FOR EACH ROW
EXECUTE FUNCTION mark_approvals_stale();


CREATE OR REPLACE FUNCTION audit_pr_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO audit_events (
        repository_id,
        event_type,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        NEW.repository_id,
        'PULL_REQUEST_STATE_CHANGED',
        'PULL_REQUEST',
        NEW.pr_id,
        jsonb_build_object(
            'status', NEW.status,
            'draft', NEW.draft,
            'merge_conflict', NEW.merge_conflict
        )
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_audit_pr
AFTER INSERT OR UPDATE OF status, draft
ON pull_requests
FOR EACH ROW
EXECUTE FUNCTION audit_pr_changes();

-- =========================================================
-- PIPELINE ELIGIBILITY FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION pipeline_is_successful(
    p_run_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    run_state pipeline_status;
    definition_id_value BIGINT;
    missing_jobs BIGINT;
BEGIN
    SELECT status, pr.definition_id
    INTO run_state, definition_id_value
    FROM pipeline_runs pr
    WHERE pr.run_id = p_run_id;

    IF NOT FOUND OR run_state <> 'SUCCESS' THEN
        RETURN FALSE;
    END IF;

    SELECT COUNT(*)
    INTO missing_jobs
    FROM pipeline_jobs pj
    LEFT JOIN job_executions je
        ON je.job_id = pj.job_id
       AND je.run_id = p_run_id
    WHERE pj.definition_id = definition_id_value
      AND pj.required = TRUE
      AND (
          je.execution_id IS NULL
          OR je.status <> 'SUCCESS'
      );

    RETURN missing_jobs = 0;
END;
$$;

-- =========================================================
-- MERGE ELIGIBILITY FUNCTION
-- =========================================================

CREATE OR REPLACE FUNCTION evaluate_merge_eligibility(
    p_pr_id BIGINT,
    p_administrator BOOLEAN DEFAULT FALSE,
    p_authorized_bypass BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    eligible BOOLEAN,
    blocker TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    pr RECORD;
    policy RECORD;
    approval_count BIGINT;
    owner_approval_count BIGINT;
    failing_check_count BIGINT;
    unresolved_count BIGINT;
    changes_requested_count BIGINT;
BEGIN
    SELECT p.*, target.branch_id AS resolved_target
    INTO pr
    FROM pull_requests p
    JOIN branches target
      ON target.branch_id = p.target_branch_id
    WHERE p.pr_id = p_pr_id;

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, 'Pull Request not found'::TEXT;
        RETURN;
    END IF;

    SELECT bp.*
    INTO policy
    FROM branch_protection_policies bp
    WHERE bp.branch_id = pr.target_branch_id;

    IF NOT FOUND THEN
        RETURN QUERY SELECT TRUE, NULL::TEXT;
        RETURN;
    END IF;

    IF (
        (p_administrator AND policy.allow_administrator_bypass)
        OR
        (p_authorized_bypass AND policy.allow_authorized_bypass)
    ) THEN
        RETURN QUERY
        SELECT
            pr.status = 'OPEN' AND NOT pr.draft,
            CASE
                WHEN pr.status <> 'OPEN' OR pr.draft
                THEN 'Invalid Pull Request state'
                ELSE NULL
            END::TEXT;
        RETURN;
    END IF;

    IF pr.status <> 'OPEN' THEN
        RETURN QUERY SELECT FALSE, 'Pull Request is not open'::TEXT;
    END IF;

    IF pr.draft THEN
        RETURN QUERY SELECT FALSE, 'Draft cannot be merged'::TEXT;
    END IF;

    IF pr.merge_conflict THEN
        RETURN QUERY SELECT FALSE, 'Merge conflict exists'::TEXT;
    END IF;

    IF NOT pr.base_synchronized THEN
        RETURN QUERY SELECT FALSE, 'Target branch is not synchronized'::TEXT;
    END IF;

    IF policy.require_resolved_conversations THEN
        SELECT COUNT(*)
        INTO unresolved_count
        FROM review_comments rc
        JOIN reviews r ON r.review_id = rc.review_id
        WHERE r.pr_id = p_pr_id
          AND rc.resolved = FALSE;

        IF unresolved_count > 0 OR NOT pr.conversations_resolved THEN
            RETURN QUERY
            SELECT FALSE, 'Unresolved review conversations'::TEXT;
        END IF;
    END IF;

    SELECT COUNT(DISTINCT r.reviewer_id)
    INTO approval_count
    FROM reviews r
    WHERE r.pr_id = p_pr_id
      AND r.decision = 'APPROVED'
      AND r.eligible_at_submission
      AND NOT r.dismissed
      AND (
          NOT policy.dismiss_stale_approvals
          OR NOT r.stale
      )
      AND EXISTS (
          SELECT 1
          FROM repository_memberships rm
          WHERE rm.user_id = r.reviewer_id
            AND rm.repository_id = pr.repository_id
            AND rm.repository_role IN (
                'OWNER', 'MAINTAINER', 'REVIEWER'
            )
      );

    IF approval_count < policy.required_approvals THEN
        RETURN QUERY
        SELECT FALSE, 'Insufficient eligible approvals'::TEXT;
    END IF;

    IF policy.require_code_owner THEN
        SELECT COUNT(DISTINCT r.reviewer_id)
        INTO owner_approval_count
        FROM reviews r
        JOIN code_owners co
          ON co.user_id = r.reviewer_id
        JOIN branch_protection_policies bp
          ON bp.policy_id = co.policy_id
        WHERE r.pr_id = p_pr_id
          AND bp.policy_id = policy.policy_id
          AND r.decision = 'APPROVED'
          AND r.eligible_at_submission
          AND NOT r.dismissed
          AND (NOT policy.dismiss_stale_approvals OR NOT r.stale);

        IF owner_approval_count = 0 THEN
            RETURN QUERY
            SELECT FALSE, 'Code-owner approval missing'::TEXT;
        END IF;
    END IF;

    SELECT COUNT(*)
    INTO changes_requested_count
    FROM reviews r
    WHERE r.pr_id = p_pr_id
      AND r.decision = 'CHANGES_REQUESTED'
      AND r.eligible_at_submission
      AND NOT r.dismissed;

    IF changes_requested_count > 0 THEN
        RETURN QUERY
        SELECT FALSE, 'Changes requested by an eligible reviewer'::TEXT;
    END IF;

    IF policy.require_linear_history
       AND pr.merge_strategy = 'MERGE_COMMIT' THEN
        RETURN QUERY
        SELECT FALSE, 'Linear history policy violated'::TEXT;
    END IF;

    IF policy.require_status_checks THEN
        SELECT COUNT(*)
        INTO failing_check_count
        FROM required_branch_checks rbc
        LEFT JOIN status_check_results scr
          ON scr.pr_id = p_pr_id
         AND scr.check_name = rbc.check_name
         AND scr.commit_sha = (
             SELECT c.commit_sha
             FROM commits c
             JOIN pull_request_commits pc
               ON pc.commit_id = c.commit_id
             WHERE pc.pr_id = p_pr_id
             ORDER BY pc.sequence_number DESC
             LIMIT 1
         )
        WHERE rbc.policy_id = policy.policy_id
          AND (
              scr.check_result_id IS NULL
              OR scr.status <> 'SUCCESS'
          );

        IF failing_check_count > 0 THEN
            RETURN QUERY
            SELECT FALSE, 'Required status checks incomplete'::TEXT;
        END IF;
    END IF;

    RETURN QUERY SELECT TRUE, NULL::TEXT;
END;
$$;

-- =========================================================
-- DEPLOYMENT ELIGIBILITY
-- =========================================================

CREATE OR REPLACE FUNCTION evaluate_deployment_eligibility(
    p_artifact_id BIGINT,
    p_environment deployment_environment,
    p_requested_by BIGINT
)
RETURNS TABLE (
    eligible BOOLEAN,
    blocker TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    artifact RECORD;
    run_success BOOLEAN;
    required_approvals INTEGER;
    actual_approvals INTEGER;
    allowed_branch BOOLEAN;
    branch_value TEXT;
BEGIN
    SELECT a.*, pr.branch_name, pr.status AS pipeline_state,
           pr.run_id, pr.repository_id
    INTO artifact
    FROM artifacts a
    JOIN pipeline_runs pr ON pr.run_id = a.run_id
    WHERE a.artifact_id = p_artifact_id;

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, 'Artifact not found'::TEXT;
        RETURN;
    END IF;

    IF NOT artifact.verified THEN
        RETURN QUERY SELECT FALSE, 'Artifact is not verified'::TEXT;
    END IF;

    IF artifact.provenance_commit <> artifact.commit_sha THEN
        -- The comparison is performed in the deployment procedure
        -- against the requested commit when a deployment is recorded.
        RETURN QUERY SELECT FALSE, 'Invalid artifact provenance'::TEXT;
    END IF;

    IF artifact.pipeline_state <> 'SUCCESS' THEN
        RETURN QUERY SELECT FALSE, 'Pipeline did not succeed'::TEXT;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM pipeline_runs p
        JOIN repositories r ON r.repository_id = p.repository_id
        WHERE p.run_id = artifact.run_id
          AND p.branch_name = r.default_branch
    )
    INTO allowed_branch;

    IF p_environment = 'PRODUCTION' AND NOT allowed_branch THEN
        RETURN QUERY
        SELECT FALSE, 'Production requires the default branch'::TEXT;
    END IF;

    IF p_environment = 'PRODUCTION' THEN
        required_approvals := 2;

        SELECT COUNT(*)
        INTO actual_approvals
        FROM deployment_approvals da
        JOIN repository_memberships rm
          ON rm.user_id = da.approver_id
         AND rm.repository_id = artifact.repository_id
        WHERE da.artifact_id = p_artifact_id
          AND da.environment = p_environment
          AND da.approved
          AND da.approver_id <> p_requested_by
          AND rm.repository_role IN ('OWNER', 'MAINTAINER');

        IF actual_approvals < required_approvals THEN
            RETURN QUERY
            SELECT FALSE, 'Insufficient production release approvals'::TEXT;
            RETURN;
        END IF;
    END IF;

    RETURN QUERY SELECT TRUE, NULL::TEXT;
END;
$$;

-- =========================================================
-- MERGE PROCEDURE
-- =========================================================

CREATE OR REPLACE PROCEDURE merge_pull_request(
    p_pr_id BIGINT,
    p_actor_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    decision RECORD;
    pr RECORD;
    latest_commit TEXT;
BEGIN
    -- Serialize merge operations for the same Pull Request.
    SELECT *
    INTO pr
    FROM pull_requests
    WHERE pr_id = p_pr_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pull Request does not exist.';
    END IF;

    SELECT *
    INTO decision
    FROM evaluate_merge_eligibility(p_pr_id, FALSE, FALSE)
    WHERE eligible = FALSE
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'Merge rejected: %', decision.blocker;
    END IF;

    SELECT c.commit_sha
    INTO latest_commit
    FROM commits c
    JOIN pull_request_commits pc
      ON pc.commit_id = c.commit_id
    WHERE pc.pr_id = p_pr_id
    ORDER BY pc.sequence_number DESC
    LIMIT 1;

    IF latest_commit IS NULL THEN
        RAISE EXCEPTION 'No commits found in Pull Request.';
    END IF;

    UPDATE branches
    SET head_commit_sha = latest_commit
    WHERE branch_id = pr.target_branch_id;

    UPDATE pull_requests
    SET status = 'MERGED',
        merged_at = NOW(),
        closed_at = NOW()
    WHERE pr_id = p_pr_id;

    INSERT INTO audit_events (
        repository_id,
        actor_id,
        event_type,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        pr.repository_id,
        p_actor_id,
        'PULL_REQUEST_MERGED',
        'PULL_REQUEST',
        p_pr_id,
        jsonb_build_object(
            'commit', latest_commit,
            'target_branch', pr.target_branch_id
        )
    );
END;
$$;

-- =========================================================
-- DEPLOYMENT PROCEDURE
-- =========================================================

CREATE OR REPLACE PROCEDURE deploy_artifact(
    p_artifact_id BIGINT,
    p_environment deployment_environment,
    p_requested_by BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    decision RECORD;
    artifact RECORD;
    deployment_id_value BIGINT;
BEGIN
    SELECT *
    INTO artifact
    FROM artifacts
    WHERE artifact_id = p_artifact_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Artifact does not exist.';
    END IF;

    SELECT *
    INTO decision
    FROM evaluate_deployment_eligibility(
        p_artifact_id,
        p_environment,
        p_requested_by
    )
    WHERE eligible = FALSE
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'Deployment blocked: %', decision.blocker;
    END IF;

    INSERT INTO deployments (
        artifact_id,
        repository_id,
        environment,
        status,
        deployed_version,
        commit_sha,
        requested_by,
        deployed_at
    )
    VALUES (
        artifact.artifact_id,
        artifact.repository_id,
        p_environment,
        'DEPLOYED',
        artifact.artifact_version,
        artifact.provenance_commit,
        p_requested_by,
        NOW()
    )
    RETURNING deployments.deployment_id
    INTO deployment_id_value;

    INSERT INTO audit_events (
        repository_id,
        actor_id,
        event_type,
        entity_type,
        entity_id,
        details
    )
    VALUES (
        artifact.repository_id,
        p_requested_by,
        'ARTIFACT_DEPLOYED',
        'DEPLOYMENT',
        deployment_id_value,
        jsonb_build_object(
            'environment', p_environment,
            'artifact', artifact.artifact_name,
            'version', artifact.artifact_version
        )
    );
END;
$$;

-- =========================================================
-- REPORTING VIEWS
-- =========================================================

CREATE OR REPLACE VIEW v_pipeline_summary AS
SELECT
    pr.run_id,
    r.repository_name,
    pr.branch_name,
    pr.commit_sha,
    pr.status,
    pr.created_at,
    pr.started_at,
    pr.finished_at,
    COUNT(je.execution_id) AS total_jobs,
    COUNT(*) FILTER (
        WHERE je.status = 'SUCCESS'
    ) AS successful_jobs,
    COUNT(*) FILTER (
        WHERE je.status = 'FAILED'
    ) AS failed_jobs,
    COUNT(*) FILTER (
        WHERE je.status = 'SKIPPED'
    ) AS skipped_jobs
FROM pipeline_runs pr
JOIN repositories r
  ON r.repository_id = pr.repository_id
LEFT JOIN job_executions je
  ON je.run_id = pr.run_id
GROUP BY
    pr.run_id,
    r.repository_name,
    pr.branch_name,
    pr.commit_sha,
    pr.status,
    pr.created_at,
    pr.started_at,
    pr.finished_at;


CREATE OR REPLACE VIEW v_deployment_history AS
SELECT
    d.deployment_id,
    r.repository_name,
    a.artifact_name,
    d.deployed_version,
    d.environment,
    d.status,
    u.username AS requested_by,
    d.requested_at,
    d.deployed_at
FROM deployments d
JOIN repositories r
  ON r.repository_id = d.repository_id
JOIN artifacts a
  ON a.artifact_id = d.artifact_id
JOIN repository_users u
  ON u.user_id = d.requested_by;


CREATE OR REPLACE VIEW v_security_risk_summary AS
SELECT
    pr.repository_id,
    r.repository_name,
    sf.severity,
    sf.remediation_status,
    COUNT(*) AS finding_count
FROM security_findings sf
JOIN job_executions je
  ON je.execution_id = sf.execution_id
JOIN pipeline_runs pr
  ON pr.run_id = je.run_id
JOIN repositories r
  ON r.repository_id = pr.repository_id
GROUP BY
    pr.repository_id,
    r.repository_name,
    sf.severity,
    sf.remediation_status;

-- =========================================================
-- SAMPLE DATA
-- =========================================================

INSERT INTO repositories (
    repository_name, owner_name, default_branch, visibility
)
VALUES (
    'enterprise-platform',
    'engineering',
    'main',
    'PRIVATE'
);

INSERT INTO repository_users (
    username, email, active, is_administrator
)
VALUES
    ('developer-01', 'developer01@example.com', TRUE, FALSE),
    ('reviewer-01', 'reviewer01@example.com', TRUE, FALSE),
    ('reviewer-02', 'reviewer02@example.com', TRUE, FALSE),
    ('security-lead', 'security@example.com', TRUE, FALSE),
    ('release-manager', 'release@example.com', TRUE, FALSE),
    ('platform-admin', 'admin@example.com', TRUE, TRUE);

INSERT INTO repository_memberships (
    repository_id, user_id, repository_role
)
SELECT
    r.repository_id,
    u.user_id,
    CASE u.username
        WHEN 'developer-01' THEN 'DEVELOPER'
        WHEN 'reviewer-01' THEN 'REVIEWER'
        WHEN 'reviewer-02' THEN 'REVIEWER'
        WHEN 'security-lead' THEN 'MAINTAINER'
        WHEN 'release-manager' THEN 'MAINTAINER'
        WHEN 'platform-admin' THEN 'OWNER'
    END
FROM repositories r
CROSS JOIN repository_users u
WHERE r.repository_name = 'enterprise-platform';

INSERT INTO branches (
    repository_id, branch_name, head_commit_sha, protected
)
SELECT repository_id, 'main',
       'a100001', TRUE
FROM repositories
WHERE repository_name = 'enterprise-platform';

INSERT INTO branches (
    repository_id, branch_name, head_commit_sha, protected
)
SELECT repository_id, 'feature/payment-api',
       'b200002', FALSE
FROM repositories
WHERE repository_name = 'enterprise-platform';

INSERT INTO commits (
    repository_id, commit_sha, author_id, commit_message
)
SELECT
    r.repository_id,
    'b200002',
    u.user_id,
    'Implement secure payment API'
FROM repositories r
JOIN repository_users u
  ON u.username = 'developer-01'
WHERE r.repository_name = 'enterprise-platform';

INSERT INTO pipeline_definitions (
    repository_id,
    pipeline_name,
    version,
    enabled,
    fail_fast,
    max_concurrency
)
SELECT
    repository_id,
    'enterprise-ci',
    1,
    TRUE,
    TRUE,
    4
FROM repositories
WHERE repository_name = 'enterprise-platform';

INSERT INTO pipeline_jobs (
    definition_id, job_name, stage_name, sequence_number,
    timeout_seconds, retry_limit, required
)
SELECT definition_id, job_name, stage_name, sequence_number,
       300, 1, TRUE
FROM pipeline_definitions
CROSS JOIN (
    VALUES
        ('build', 'BUILD', 1),
        ('unit-tests', 'UNIT_TEST', 2),
        ('integration-tests', 'INTEGRATION_TEST', 3),
        ('security-scan', 'SECURITY', 4),
        ('package', 'PACKAGE', 5)
) AS jobs(job_name, stage_name, sequence_number)
WHERE pipeline_name = 'enterprise-ci';

INSERT INTO job_dependencies (job_id, depends_on_job_id)
SELECT child.job_id, parent.job_id
FROM pipeline_jobs child
JOIN pipeline_jobs parent
  ON parent.definition_id = child.definition_id
WHERE child.job_name IN (
    'unit-tests', 'integration-tests', 'security-scan'
)
AND parent.job_name = 'build';

INSERT INTO job_dependencies (job_id, depends_on_job_id)
SELECT package_job.job_id, upstream.job_id
FROM pipeline_jobs package_job
JOIN pipeline_jobs upstream
  ON upstream.definition_id = package_job.definition_id
WHERE package_job.job_name = 'package'
AND upstream.job_name IN (
    'unit-tests', 'integration-tests', 'security-scan'
);

INSERT INTO pull_requests (
    repository_id,
    source_branch_id,
    target_branch_id,
    created_by,
    title,
    description,
    status,
    draft,
    merge_strategy
)
SELECT
    r.repository_id,
    source.branch_id,
    target.branch_id,
    u.user_id,
    'Implement secure payment API',
    'Adds payment validation, API integration and security controls.',
    'OPEN',
    FALSE,
    'SQUASH'
FROM repositories r
JOIN branches source
  ON source.repository_id = r.repository_id
 AND source.branch_name = 'feature/payment-api'
JOIN branches target
  ON target.repository_id = r.repository_id
 AND target.branch_name = 'main'
JOIN repository_users u
  ON u.username = 'developer-01'
WHERE r.repository_name = 'enterprise-platform';

INSERT INTO pull_request_commits (pr_id, commit_id, sequence_number)
SELECT p.pr_id, c.commit_id, 1
FROM pull_requests p
JOIN commits c
  ON c.repository_id = p.repository_id
 AND c.commit_sha = 'b200002'
WHERE p.title = 'Implement secure payment API';

INSERT INTO reviews (
    pr_id, reviewer_id, decision,
    eligible_at_submission, commit_sha
)
SELECT
    p.pr_id,
    u.user_id,
    'APPROVED',
    TRUE,
    'b200002'
FROM pull_requests p
CROSS JOIN repository_users u
WHERE p.title = 'Implement secure payment API'
AND u.username IN (
    'reviewer-01',
    'reviewer-02',
    'security-lead'
);

INSERT INTO review_comments (
    review_id,
    file_path,
    line_number,
    comment_body,
    resolved
)
SELECT
    review_id,
    'src/payment/PaymentService.java',
    42,
    'Validate the transaction amount before processing.',
    TRUE
FROM reviews
WHERE reviewer_id = (
    SELECT user_id
    FROM repository_users
    WHERE username = 'reviewer-01'
)
AND pr_id = (
    SELECT pr_id
    FROM pull_requests
    WHERE title = 'Implement secure payment API'
);

INSERT INTO branch_protection_policies (
    branch_id,
    required_approvals,
    require_code_owner,
    dismiss_stale_approvals,
    require_resolved_conversations,
    require_linear_history,
    require_status_checks,
    block_direct_push,
    block_force_push,
    block_branch_deletion,
    allow_administrator_bypass,
    allow_authorized_bypass
)
SELECT
    branch_id,
    2,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    FALSE,
    FALSE
FROM branches
WHERE branch_name = 'main';

INSERT INTO required_branch_checks (policy_id, check_name)
SELECT policy_id, check_name
FROM branch_protection_policies
CROSS JOIN (
    VALUES
        ('build'),
        ('unit-tests'),
        ('integration-tests'),
        ('security-scan')
) AS checks(check_name);

INSERT INTO code_owners (policy_id, user_id)
SELECT
    bp.policy_id,
    u.user_id
FROM branch_protection_policies bp
JOIN branches b ON b.branch_id = bp.branch_id
JOIN repository_users u ON u.username = 'security-lead'
WHERE b.branch_name = 'main';

INSERT INTO pipeline_runs (
    definition_id,
    repository_id,
    pr_id,
    commit_sha,
    branch_name,
    status,
    started_at,
    finished_at,
    triggered_by
)
SELECT
    pd.definition_id,
    r.repository_id,
    p.pr_id,
    'b200002',
    'main',
    'SUCCESS',
    NOW() - INTERVAL '10 minutes',
    NOW() - INTERVAL '8 minutes',
    u.user_id
FROM pipeline_definitions pd
JOIN repositories r
  ON r.repository_id = pd.repository_id
JOIN pull_requests p
  ON p.repository_id = r.repository_id
JOIN repository_users u
  ON u.username = 'developer-01'
WHERE pd.pipeline_name = 'enterprise-ci';

INSERT INTO job_executions (
    run_id, job_id, status, attempt_number,
    started_at, finished_at, exit_code
)
SELECT
    pr.run_id,
    pj.job_id,
    'SUCCESS',
    1,
    NOW() - INTERVAL '10 minutes',
    NOW() - INTERVAL '9 minutes',
    0
FROM pipeline_runs pr
JOIN pipeline_jobs pj
  ON pj.definition_id = pr.definition_id;

INSERT INTO test_results (
    execution_id,
    test_suite,
    total_tests,
    passed_tests,
    failed_tests,
    skipped_tests,
    execution_time_ms
)
SELECT
    je.execution_id,
    'unit-tests',
    120,
    120,
    0,
    0,
    2400
FROM job_executions je
JOIN pipeline_jobs pj ON pj.job_id = je.job_id
WHERE pj.job_name = 'unit-tests';

INSERT INTO security_findings (
    execution_id,
    vulnerability_id,
    severity,
    component,
    description,
    remediation_status
)
SELECT
    je.execution_id,
    'CVE-EXAMPLE-0001',
    'LOW',
    'example-library',
    'Low-severity dependency advisory.',
    'OPEN'
FROM job_executions je
JOIN pipeline_jobs pj ON pj.job_id = je.job_id
WHERE pj.job_name = 'security-scan';

INSERT INTO status_check_results (
    run_id,
    pr_id,
    check_name,
    status,
    required,
    commit_sha,
    details,
    started_at,
    completed_at
)
SELECT
    pr.run_id,
    pr.pr_id,
    checks.check_name,
    'SUCCESS',
    TRUE,
    'b200002',
    'Automated check passed.',
    NOW() - INTERVAL '9 minutes',
    NOW() - INTERVAL '8 minutes'
FROM pipeline_runs pr
CROSS JOIN (
    VALUES
        ('build'),
        ('unit-tests'),
        ('integration-tests'),
        ('security-scan')
) AS checks(check_name);

INSERT INTO artifacts (
    run_id,
    repository_id,
    artifact_name,
    artifact_version,
    artifact_type,
    checksum_sha256,
    storage_uri,
    provenance_commit,
    verified
)
SELECT
    pr.run_id,
    pr.repository_id,
    'enterprise-payment-api',
    '4.0.0',
    'CONTAINER',
    encode(digest('enterprise-payment-api:4.0.0', 'sha256'), 'hex'),
    'registry.internal/enterprise/payment-api:4.0.0',
    'b200002',
    TRUE
FROM pipeline_runs pr;

-- Production approvals require distinct authorized approvers.
INSERT INTO deployment_approvals (
    artifact_id,
    approver_id,
    environment,
    approved,
    comment
)
SELECT
    a.artifact_id,
    u.user_id,
    'PRODUCTION',
    TRUE,
    'Release review completed.'
FROM artifacts a
CROSS JOIN repository_users u
WHERE u.username IN ('reviewer-02', 'security-lead');

-- =========================================================
-- RETRIEVAL AND EVALUATION QUERIES
-- =========================================================

-- 1. Pipeline execution report.
SELECT *
FROM v_pipeline_summary
ORDER BY created_at DESC;

-- 2. Dependency graph retrieval.
SELECT
    parent.job_name AS dependency,
    child.job_name AS dependent_job
FROM job_dependencies jd
JOIN pipeline_jobs child
  ON child.job_id = jd.job_id
JOIN pipeline_jobs parent
  ON parent.job_id = jd.depends_on_job_id
ORDER BY child.sequence_number;

-- 3. Test quality metrics.
SELECT
    SUM(total_tests) AS total_tests,
    SUM(passed_tests) AS passed_tests,
    SUM(failed_tests) AS failed_tests,
    ROUND(
        100.0 * SUM(passed_tests) /
        NULLIF(SUM(total_tests), 0),
        2
    ) AS pass_percentage
FROM test_results;

-- 4. Security risk report.
SELECT *
FROM v_security_risk_summary
ORDER BY
    CASE severity
        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'MEDIUM' THEN 3
        WHEN 'LOW' THEN 4
        ELSE 5
    END;

-- 5. Review and approval report.
SELECT
    p.pr_id,
    p.title,
    COUNT(DISTINCT r.reviewer_id)
        FILTER (
            WHERE r.decision = 'APPROVED'
              AND r.eligible_at_submission
              AND NOT r.dismissed
              AND NOT r.stale
        ) AS active_approvals,
    COUNT(*) FILTER (
        WHERE r.decision = 'CHANGES_REQUESTED'
          AND NOT r.dismissed
    ) AS change_requests,
    COUNT(DISTINCT rc.comment_id)
        FILTER (WHERE NOT rc.resolved) AS unresolved_comments
FROM pull_requests p
LEFT JOIN reviews r ON r.pr_id = p.pr_id
LEFT JOIN review_comments rc ON rc.review_id = r.review_id
GROUP BY p.pr_id, p.title;

-- 6. Evaluate merge eligibility.
SELECT *
FROM evaluate_merge_eligibility(
    (SELECT pr_id FROM pull_requests
     WHERE title = 'Implement secure payment API')
);

-- 7. Pipeline success eligibility.
SELECT
    run_id,
    status,
    pipeline_is_successful(run_id) AS eligible_pipeline
FROM pipeline_runs;

-- 8. Artifact inventory.
SELECT
    artifact_name,
    artifact_version,
    checksum_sha256,
    verified,
    provenance_commit
FROM artifacts;

-- =========================================================
-- TRANSACTIONAL MERGE AND DEPLOYMENT DEMONSTRATION
-- =========================================================

-- Merge execution is atomic: failed governance checks roll back
-- the branch update, Pull Request state and audit record.

DO $$
DECLARE
    pr_value BIGINT;
    actor_value BIGINT;
BEGIN
    SELECT pr_id INTO pr_value
    FROM pull_requests
    WHERE title = 'Implement secure payment API';

    SELECT user_id INTO actor_value
    FROM repository_users
    WHERE username = 'release-manager';

    IF EXISTS (
        SELECT 1
        FROM evaluate_merge_eligibility(pr_value, FALSE, FALSE)
        WHERE eligible = FALSE
    ) THEN
        RAISE NOTICE 'Merge correctly blocked or requires further validation.';
    ELSE
        CALL merge_pull_request(pr_value, actor_value);
    END IF;
END;
$$;

-- Production deployment is attempted only if its approval
-- and artifact integrity requirements are satisfied.
DO $$
DECLARE
    artifact_value BIGINT;
    actor_value BIGINT;
    deployment_decision RECORD;
BEGIN
    SELECT artifact_id INTO artifact_value
    FROM artifacts
    WHERE artifact_name = 'enterprise-payment-api';

    SELECT user_id INTO actor_value
    FROM repository_users
    WHERE username = 'release-manager';

    SELECT *
    INTO deployment_decision
    FROM evaluate_deployment_eligibility(
        artifact_value,
        'PRODUCTION',
        actor_value
    );

    IF deployment_decision.eligible THEN
        CALL deploy_artifact(
            artifact_value,
            'PRODUCTION',
            actor_value
        );
    ELSE
        RAISE NOTICE 'Production deployment blocked: %',
            deployment_decision.blocker;
    END IF;
END;
$$;

-- =========================================================
-- FAILURE CASE DEMONSTRATIONS
-- =========================================================

-- A draft Pull Request cannot be merged.
INSERT INTO pull_requests (
    repository_id,
    source_branch_id,
    target_branch_id,
    created_by,
    title,
    status,
    draft,
    merge_strategy
)
SELECT
    r.repository_id,
    source.branch_id,
    target.branch_id,
    u.user_id,
    'Incomplete database migration',
    'DRAFT',
    TRUE,
    'SQUASH'
FROM repositories r
JOIN branches source
  ON source.repository_id = r.repository_id
 AND source.branch_name = 'feature/payment-api'
JOIN branches target
  ON target.repository_id = r.repository_id
 AND target.branch_name = 'main'
JOIN repository_users u
  ON u.username = 'developer-01'
WHERE r.repository_name = 'enterprise-platform';

-- An unsuccessful pipeline cannot qualify as a release.
INSERT INTO pipeline_runs (
    definition_id,
    repository_id,
    commit_sha,
    branch_name,
    status,
    triggered_by
)
SELECT
    pd.definition_id,
    pd.repository_id,
    'c300003',
    'feature/payment-api',
    'FAILED',
    u.user_id
FROM pipeline_definitions pd
JOIN repository_users u ON u.username = 'developer-01'
WHERE pd.pipeline_name = 'enterprise-ci';

-- Failed and skipped jobs remain distinct states.
SELECT
    status,
    COUNT(*) AS execution_count
FROM job_executions
GROUP BY status
ORDER BY status;

-- Unresolved comments block merge eligibility.
SELECT
    r.pr_id,
    COUNT(*) AS unresolved_discussions
FROM reviews r
JOIN review_comments rc ON rc.review_id = r.review_id
WHERE rc.resolved = FALSE
GROUP BY r.pr_id;

-- =========================================================
-- AUDIT AND FINAL REPORTING
-- =========================================================

SELECT
    event_type,
    entity_type,
    entity_id,
    occurred_at,
    details
FROM audit_events
ORDER BY occurred_at DESC;

SELECT *
FROM v_deployment_history
ORDER BY requested_at DESC;

COMMIT;
