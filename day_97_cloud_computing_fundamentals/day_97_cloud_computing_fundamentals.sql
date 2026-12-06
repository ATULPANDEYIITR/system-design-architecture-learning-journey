-- ============================================================
-- CLOUD COMPUTING FUNDAMENTALS
-- Infrastructure as a Service (IaaS)
-- Platform as a Service (PaaS)
-- Software as a Service (SaaS)
--
-- PostgreSQL 15+
--
-- Database features:
-- 1. Cloud provider and regional management
-- 2. Customer and tenant management
-- 3. IaaS, PaaS and SaaS service catalog
-- 4. Resource provisioning and lifecycle
-- 5. Compute, memory and storage allocation
-- 6. Pricing and cost calculation
-- 7. Shared responsibility
-- 8. Security assessment
-- 9. Usage monitoring
-- 10. Budget enforcement
-- 11. Audit history
-- 12. Reporting and capacity evaluation
--
-- Run as a database owner in a dedicated database.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS cloud_platform;

SET search_path TO cloud_platform, public;

-- ------------------------------------------------------------
-- ENUM TYPES
-- ------------------------------------------------------------

CREATE TYPE service_model AS ENUM (
    'IaaS',
    'PaaS',
    'SaaS'
);

CREATE TYPE resource_state AS ENUM (
    'REQUESTED',
    'PROVISIONING',
    'RUNNING',
    'STOPPED',
    'FAILED',
    'TERMINATED'
);

CREATE TYPE responsibility_type AS ENUM (
    'PROVIDER',
    'CUSTOMER',
    'SHARED'
);

CREATE TYPE security_status AS ENUM (
    'COMPLIANT',
    'NON_COMPLIANT',
    'UNDER_REVIEW'
);

CREATE TYPE cloud_environment AS ENUM (
    'DEVELOPMENT',
    'TESTING',
    'PRODUCTION'
);

-- ------------------------------------------------------------
-- CLOUD PROVIDERS
-- ------------------------------------------------------------

CREATE TABLE cloud_providers (
    provider_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provider_name VARCHAR(120) NOT NULL UNIQUE,
    provider_description TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- CLOUD REGIONS
-- ------------------------------------------------------------

CREATE TABLE cloud_regions (
    region_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provider_id BIGINT NOT NULL
        REFERENCES cloud_providers(provider_id),
    region_code VARCHAR(50) NOT NULL,
    country_code CHAR(2) NOT NULL,
    availability_zones TEXT[] NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    UNIQUE(provider_id, region_code),
    CHECK(cardinality(availability_zones) > 0)
);

-- ------------------------------------------------------------
-- CUSTOMERS AND TENANTS
-- ------------------------------------------------------------

CREATE TABLE customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_name VARCHAR(150) NOT NULL,
    email VARCHAR(254) NOT NULL UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK(length(trim(customer_name)) > 0)
);

CREATE TABLE tenants (
    tenant_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id BIGINT NOT NULL
        REFERENCES customers(customer_id),
    tenant_name VARCHAR(120) NOT NULL,
    monthly_budget NUMERIC(14,2) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(customer_id, tenant_name),
    CHECK(monthly_budget >= 0)
);

-- ------------------------------------------------------------
-- CLOUD SERVICE CATALOG
-- ------------------------------------------------------------

CREATE TABLE cloud_services (
    service_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provider_id BIGINT NOT NULL
        REFERENCES cloud_providers(provider_id),
    model service_model NOT NULL,
    service_name VARCHAR(150) NOT NULL,
    description TEXT NOT NULL,
    customer_control_level VARCHAR(30) NOT NULL,
    managed_by_provider BOOLEAN NOT NULL DEFAULT TRUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    UNIQUE(provider_id, service_name),
    CHECK(customer_control_level IN ('LOW', 'MEDIUM', 'HIGH'))
);

-- ------------------------------------------------------------
-- SERVICE RESPONSIBILITY MATRIX
-- ------------------------------------------------------------

CREATE TABLE responsibility_rules (
    rule_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    model service_model NOT NULL,
    component_name VARCHAR(100) NOT NULL,
    responsible_party responsibility_type NOT NULL,
    explanation TEXT NOT NULL,
    UNIQUE(model, component_name)
);

-- ------------------------------------------------------------
-- SERVICE PRICING
-- ------------------------------------------------------------

CREATE TABLE service_pricing (
    pricing_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id BIGINT NOT NULL
        REFERENCES cloud_services(service_id),
    cpu_hourly_rate NUMERIC(12,6) NOT NULL,
    memory_gb_hourly_rate NUMERIC(12,6) NOT NULL,
    storage_gb_monthly_rate NUMERIC(12,6) NOT NULL,
    effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    CHECK(cpu_hourly_rate >= 0),
    CHECK(memory_gb_hourly_rate >= 0),
    CHECK(storage_gb_monthly_rate >= 0)
);

CREATE UNIQUE INDEX uq_active_service_pricing
ON service_pricing(service_id)
WHERE active = TRUE;

-- ------------------------------------------------------------
-- CLOUD RESOURCES
-- ------------------------------------------------------------

CREATE TABLE cloud_resources (
    resource_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tenant_id BIGINT NOT NULL
        REFERENCES tenants(tenant_id),
    service_id BIGINT NOT NULL
        REFERENCES cloud_services(service_id),
    region_id BIGINT NOT NULL
        REFERENCES cloud_regions(region_id),
    pricing_id BIGINT NOT NULL
        REFERENCES service_pricing(pricing_id),

    resource_name VARCHAR(150) NOT NULL,
    environment cloud_environment NOT NULL,

    cpu_cores INTEGER NOT NULL,
    memory_gb INTEGER NOT NULL,
    storage_gb INTEGER NOT NULL,
    monthly_hours INTEGER NOT NULL DEFAULT 200,

    state resource_state NOT NULL DEFAULT 'REQUESTED',

    encryption_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    mfa_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    backup_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    public_access BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE(tenant_id, resource_name),

    CHECK(cpu_cores BETWEEN 1 AND 256),
    CHECK(memory_gb BETWEEN 1 AND 4096),
    CHECK(storage_gb BETWEEN 1 AND 100000),
    CHECK(monthly_hours BETWEEN 0 AND 744)
);

CREATE INDEX idx_resources_tenant_state
ON cloud_resources(tenant_id, state);

CREATE INDEX idx_resources_service
ON cloud_resources(service_id);

CREATE INDEX idx_resources_region_state
ON cloud_resources(region_id, state);

-- ------------------------------------------------------------
-- RESOURCE TAGS
-- ------------------------------------------------------------

CREATE TABLE resource_tags (
    resource_id BIGINT NOT NULL
        REFERENCES cloud_resources(resource_id)
        ON DELETE CASCADE,
    tag_key VARCHAR(64) NOT NULL,
    tag_value VARCHAR(256) NOT NULL,
    PRIMARY KEY(resource_id, tag_key)
);

-- ------------------------------------------------------------
-- SECURITY ASSESSMENTS
-- ------------------------------------------------------------

CREATE TABLE security_assessments (
    assessment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource_id BIGINT NOT NULL
        REFERENCES cloud_resources(resource_id),
    status security_status NOT NULL,
    encryption_passed BOOLEAN NOT NULL,
    mfa_passed BOOLEAN NOT NULL,
    backup_passed BOOLEAN NOT NULL,
    network_passed BOOLEAN NOT NULL,
    findings JSONB NOT NULL DEFAULT '[]'::JSONB,
    assessed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK(jsonb_typeof(findings) = 'array')
);

CREATE INDEX idx_security_resource_date
ON security_assessments(resource_id, assessed_at DESC);

-- ------------------------------------------------------------
-- RESOURCE USAGE
-- ------------------------------------------------------------

CREATE TABLE resource_usage (
    usage_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource_id BIGINT NOT NULL
        REFERENCES cloud_resources(resource_id),
    cpu_utilization NUMERIC(5,2) NOT NULL,
    memory_utilization NUMERIC(5,2) NOT NULL,
    storage_utilization NUMERIC(5,2) NOT NULL,
    network_inbound_mb NUMERIC(14,2) NOT NULL DEFAULT 0,
    network_outbound_mb NUMERIC(14,2) NOT NULL DEFAULT 0,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK(cpu_utilization BETWEEN 0 AND 100),
    CHECK(memory_utilization BETWEEN 0 AND 100),
    CHECK(storage_utilization BETWEEN 0 AND 100),
    CHECK(network_inbound_mb >= 0),
    CHECK(network_outbound_mb >= 0)
);

CREATE INDEX idx_resource_usage_date
ON resource_usage(resource_id, recorded_at DESC);

-- ------------------------------------------------------------
-- AUDIT EVENTS
-- ------------------------------------------------------------

CREATE TABLE cloud_audit_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource_id BIGINT
        REFERENCES cloud_resources(resource_id),
    tenant_id BIGINT
        REFERENCES tenants(tenant_id),
    actor VARCHAR(120) NOT NULL,
    action VARCHAR(100) NOT NULL,
    event_details JSONB NOT NULL DEFAULT '{}'::JSONB,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK(jsonb_typeof(event_details) = 'object')
);

CREATE INDEX idx_audit_tenant_date
ON cloud_audit_events(tenant_id, occurred_at DESC);

-- ------------------------------------------------------------
-- RESOURCE COST FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION calculate_resource_cost(
    p_resource_id BIGINT
)
RETURNS NUMERIC(14,2)
LANGUAGE SQL
STABLE
AS $$
    SELECT ROUND(
        (
            r.cpu_cores * p.cpu_hourly_rate * r.monthly_hours
            +
            r.memory_gb * p.memory_gb_hourly_rate * r.monthly_hours
            +
            r.storage_gb * p.storage_gb_monthly_rate
        ),
        2
    )
    FROM cloud_resources r
    JOIN service_pricing p
      ON p.pricing_id = r.pricing_id
    WHERE r.resource_id = p_resource_id;
$$;

-- ------------------------------------------------------------
-- RESOURCE COST VIEW
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW resource_cost_report AS
SELECT
    r.resource_id,
    t.tenant_name,
    c.customer_name,
    s.service_name,
    s.model,
    r.resource_name,
    r.state,
    r.cpu_cores,
    r.memory_gb,
    r.storage_gb,
    r.monthly_hours,
    calculate_resource_cost(r.resource_id) AS monthly_cost
FROM cloud_resources r
JOIN tenants t ON t.tenant_id = r.tenant_id
JOIN customers c ON c.customer_id = t.customer_id
JOIN cloud_services s ON s.service_id = r.service_id;

-- ------------------------------------------------------------
-- RESOURCE LIFECYCLE VALIDATION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION validate_resource_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.state = 'REQUESTED'
            AND NEW.state IN ('PROVISIONING', 'FAILED'))
        OR
        (OLD.state = 'PROVISIONING'
            AND NEW.state IN ('RUNNING', 'FAILED'))
        OR
        (OLD.state = 'RUNNING'
            AND NEW.state IN ('STOPPED', 'TERMINATED', 'FAILED'))
        OR
        (OLD.state = 'STOPPED'
            AND NEW.state IN ('RUNNING', 'TERMINATED', 'FAILED'))
        OR
        (OLD.state = 'FAILED'
            AND NEW.state = 'TERMINATED')
    ) THEN
        RAISE EXCEPTION
            'Invalid resource state transition: % -> %',
            OLD.state,
            NEW.state;
    END IF;

    NEW.updated_at := NOW();

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_resource_transition
BEFORE UPDATE OF state
ON cloud_resources
FOR EACH ROW
EXECUTE FUNCTION validate_resource_transition();

-- ------------------------------------------------------------
-- AUTOMATIC AUDIT TRIGGER
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION audit_resource_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO cloud_audit_events (
        resource_id,
        tenant_id,
        actor,
        action,
        event_details
    )
    VALUES (
        NEW.resource_id,
        NEW.tenant_id,
        COALESCE(
            NULLIF(current_setting('app.actor', TRUE), ''),
            SESSION_USER
        ),
        CASE
            WHEN TG_OP = 'INSERT' THEN 'RESOURCE_CREATED'
            ELSE 'RESOURCE_UPDATED'
        END,
        jsonb_build_object(
            'resource_name', NEW.resource_name,
            'state', NEW.state,
            'environment', NEW.environment
        )
    );

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_resource_audit
AFTER INSERT OR UPDATE
ON cloud_resources
FOR EACH ROW
EXECUTE FUNCTION audit_resource_change();

-- ------------------------------------------------------------
-- SECURITY ASSESSMENT FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION evaluate_resource_security(
    p_resource_id BIGINT
)
RETURNS TABLE (
    control_name TEXT,
    passed BOOLEAN
)
LANGUAGE SQL
STABLE
AS $$
    SELECT 'ENCRYPTION'::TEXT, r.encryption_enabled
    FROM cloud_resources r
    WHERE r.resource_id = p_resource_id

    UNION ALL

    SELECT 'MFA'::TEXT, r.mfa_enabled
    FROM cloud_resources r
    WHERE r.resource_id = p_resource_id

    UNION ALL

    SELECT 'PRODUCTION_BACKUP'::TEXT,
        CASE
            WHEN r.environment = 'PRODUCTION'
                THEN r.backup_enabled
            ELSE TRUE
        END
    FROM cloud_resources r
    WHERE r.resource_id = p_resource_id

    UNION ALL

    SELECT 'NETWORK_REVIEW'::TEXT,
        NOT r.public_access
    FROM cloud_resources r
    WHERE r.resource_id = p_resource_id;
$$;

-- ------------------------------------------------------------
-- MONTHLY TENANT COST
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION calculate_tenant_cost(
    p_tenant_id BIGINT
)
RETURNS NUMERIC(14,2)
LANGUAGE SQL
STABLE
AS $$
    SELECT COALESCE(SUM(monthly_cost), 0)
    FROM resource_cost_report
    WHERE tenant_id = p_tenant_id
      AND state NOT IN ('TERMINATED', 'FAILED');
$$;

-- ------------------------------------------------------------
-- PROVISIONING PROCEDURE
--
-- Locks the tenant row to serialize budget-sensitive
-- provisioning requests for the same tenant.
-- ------------------------------------------------------------

CREATE OR REPLACE PROCEDURE provision_resource(
    p_tenant_id BIGINT,
    p_service_id BIGINT,
    p_region_id BIGINT,
    p_resource_name VARCHAR(150),
    p_environment cloud_environment,
    p_cpu INTEGER,
    p_memory INTEGER,
    p_storage INTEGER,
    p_monthly_hours INTEGER,
    p_encryption BOOLEAN,
    p_mfa BOOLEAN,
    p_backup BOOLEAN,
    p_public_access BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_budget NUMERIC(14,2);
    v_existing_cost NUMERIC(14,2);
    v_pricing_id BIGINT;
    v_provider_id BIGINT;
    v_region_provider BIGINT;
    v_service_model service_model;
    v_resource_cost NUMERIC(14,2);
    v_resource_id BIGINT;
BEGIN
    SELECT monthly_budget
    INTO v_budget
    FROM tenants
    WHERE tenant_id = p_tenant_id
      AND active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active tenant not found';
    END IF;

    IF p_cpu NOT BETWEEN 1 AND 256
       OR p_memory NOT BETWEEN 1 AND 4096
       OR p_storage NOT BETWEEN 1 AND 100000
       OR p_monthly_hours NOT BETWEEN 0 AND 744 THEN
        RAISE EXCEPTION 'Invalid resource capacity';
    END IF;

    SELECT
        s.provider_id,
        s.model,
        sp.pricing_id,
        sp.cpu_hourly_rate,
        sp.memory_gb_hourly_rate,
        sp.storage_gb_monthly_rate
    INTO
        v_provider_id,
        v_service_model,
        v_pricing_id,
        STRICT
        v_pricing_id,
        v_pricing_id,
        v_pricing_id
    FROM cloud_services s
    JOIN service_pricing sp
      ON sp.service_id = s.service_id
    WHERE s.service_id = p_service_id
      AND s.active = TRUE
      AND sp.active = TRUE;

END;
$$;

-- Replace the procedure body with the complete validated
-- implementation below.
CREATE OR REPLACE PROCEDURE provision_cloud_resource(
    p_tenant_id BIGINT,
    p_service_id BIGINT,
    p_region_id BIGINT,
    p_resource_name VARCHAR(150),
    p_environment cloud_environment,
    p_cpu INTEGER,
    p_memory INTEGER,
    p_storage INTEGER,
    p_monthly_hours INTEGER,
    p_encryption BOOLEAN,
    p_mfa BOOLEAN,
    p_backup BOOLEAN,
    p_public_access BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_budget NUMERIC(14,2);
    v_existing_cost NUMERIC(14,2);
    v_pricing_id BIGINT;
    v_provider_id BIGINT;
    v_region_provider BIGINT;
    v_cpu_rate NUMERIC(12,6);
    v_memory_rate NUMERIC(12,6);
    v_storage_rate NUMERIC(12,6);
    v_cost NUMERIC(14,2);
    v_resource_id BIGINT;
BEGIN
    SELECT monthly_budget
    INTO v_budget
    FROM tenants
    WHERE tenant_id = p_tenant_id
      AND active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active tenant not found';
    END IF;

    IF p_cpu NOT BETWEEN 1 AND 256
       OR p_memory NOT BETWEEN 1 AND 4096
       OR p_storage NOT BETWEEN 1 AND 100000
       OR p_monthly_hours NOT BETWEEN 0 AND 744 THEN
        RAISE EXCEPTION 'Invalid resource specification';
    END IF;

    SELECT
        s.provider_id,
        sp.pricing_id,
        sp.cpu_hourly_rate,
        sp.memory_gb_hourly_rate,
        sp.storage_gb_monthly_rate
    INTO
        v_provider_id,
        v_pricing_id,
        v_cpu_rate,
        v_memory_rate,
        v_storage_rate
    FROM cloud_services s
    JOIN service_pricing sp
      ON sp.service_id = s.service_id
    WHERE s.service_id = p_service_id
      AND s.active = TRUE
      AND sp.active = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active service pricing not found';
    END IF;

    SELECT provider_id
    INTO v_region_provider
    FROM cloud_regions
    WHERE region_id = p_region_id
      AND active = TRUE;

    IF NOT FOUND OR v_region_provider <> v_provider_id THEN
        RAISE EXCEPTION 'Invalid service region';
    END IF;

    IF p_public_access THEN
        RAISE EXCEPTION
            'Public access requires a separately approved provisioning workflow';
    END IF;

    IF NOT p_encryption OR NOT p_mfa THEN
        RAISE EXCEPTION
            'Encryption and MFA are mandatory provisioning controls';
    END IF;

    IF p_environment = 'PRODUCTION' AND NOT p_backup THEN
        RAISE EXCEPTION
            'Production resources require backups';
    END IF;

    v_cost := ROUND(
        (
            p_cpu * v_cpu_rate * p_monthly_hours
            +
            p_memory * v_memory_rate * p_monthly_hours
            +
            p_storage * v_storage_rate
        ),
        2
    );

    v_existing_cost := calculate_tenant_cost(p_tenant_id);

    IF v_existing_cost + v_cost > v_budget THEN
        RAISE EXCEPTION
            'Budget exceeded: current %, requested %, budget %',
            v_existing_cost,
            v_cost,
            v_budget;
    END IF;

    INSERT INTO cloud_resources (
        tenant_id,
        service_id,
        region_id,
        pricing_id,
        resource_name,
        environment,
        cpu_cores,
        memory_gb,
        storage_gb,
        monthly_hours,
        state,
        encryption_enabled,
        mfa_enabled,
        backup_enabled,
        public_access
    )
    VALUES (
        p_tenant_id,
        p_service_id,
        p_region_id,
        v_pricing_id,
        p_resource_name,
        p_environment,
        p_cpu,
        p_memory,
        p_storage,
        p_monthly_hours,
        'RUNNING',
        p_encryption,
        p_mfa,
        p_backup,
        p_public_access
    )
    RETURNING resource_id INTO v_resource_id;

    PERFORM set_config('app.actor', 'cloud-provisioning-service', TRUE);

    RAISE NOTICE
        'Provisioned resource %. Estimated monthly cost: %',
        v_resource_id,
        v_cost;
END;
$$;

-- ------------------------------------------------------------
-- REPORTING VIEWS
-- ------------------------------------------------------------

CREATE OR REPLACE VIEW tenant_cost_summary AS
SELECT
    t.tenant_id,
    t.tenant_name,
    t.monthly_budget,
    calculate_tenant_cost(t.tenant_id) AS projected_cost,
    t.monthly_budget -
        calculate_tenant_cost(t.tenant_id) AS remaining_budget
FROM tenants t
WHERE t.active = TRUE;

CREATE OR REPLACE VIEW cloud_model_summary AS
SELECT
    s.model,
    COUNT(r.resource_id) AS resource_count,
    COALESCE(SUM(calculate_resource_cost(r.resource_id)), 0)
        AS estimated_monthly_cost,
    COALESCE(AVG(r.cpu_cores), 0) AS average_cpu,
    COALESCE(AVG(r.memory_gb), 0) AS average_memory_gb
FROM cloud_services s
LEFT JOIN cloud_resources r
    ON r.service_id = s.service_id
   AND r.state NOT IN ('TERMINATED', 'FAILED')
GROUP BY s.model;

CREATE OR REPLACE VIEW cloud_security_report AS
SELECT
    r.resource_id,
    r.resource_name,
    r.environment,
    s.model,
    evaluate_resource_security(r.resource_id) AS control_evaluation
FROM cloud_resources r
JOIN cloud_services s
    ON s.service_id = r.service_id;

-- ------------------------------------------------------------
-- SAMPLE PROVIDER DATA
-- ------------------------------------------------------------

INSERT INTO cloud_providers (
    provider_name,
    provider_description
)
VALUES
(
    'ExampleCloud',
    'Demonstration cloud infrastructure and software provider'
),
(
    'RegionalCloud',
    'Regional cloud service provider'
);

INSERT INTO cloud_regions (
    provider_id,
    region_code,
    country_code,
    availability_zones
)
SELECT
    provider_id,
    'ap-south-1',
    'IN',
    ARRAY['ap-south-1a', 'ap-south-1b', 'ap-south-1c']
FROM cloud_providers
WHERE provider_name = 'ExampleCloud';

INSERT INTO cloud_regions (
    provider_id,
    region_code,
    country_code,
    availability_zones
)
SELECT
    provider_id,
    'eu-west-1',
    'IE',
    ARRAY['eu-west-1a', 'eu-west-1b']
FROM cloud_providers
WHERE provider_name = 'ExampleCloud';

-- ------------------------------------------------------------
-- SAMPLE CUSTOMERS AND TENANTS
-- ------------------------------------------------------------

INSERT INTO customers (customer_name, email)
VALUES
('Enterprise Technology Ltd', 'technology@example.org'),
('Digital Services Group', 'digital@example.org');

INSERT INTO tenants (
    customer_id,
    tenant_name,
    monthly_budget
)
SELECT
    customer_id,
    'Production',
    10000
FROM customers
WHERE customer_name = 'Enterprise Technology Ltd';

INSERT INTO tenants (
    customer_id,
    tenant_name,
    monthly_budget
)
SELECT
    customer_id,
    'Development',
    5000
FROM customers
WHERE customer_name = 'Enterprise Technology Ltd';

INSERT INTO tenants (
    customer_id,
    tenant_name,
    monthly_budget
)
SELECT
    customer_id,
    'Business Applications',
    3000
FROM customers
WHERE customer_name = 'Digital Services Group';

-- ------------------------------------------------------------
-- SERVICE CATALOG
-- ------------------------------------------------------------

INSERT INTO cloud_services (
    provider_id,
    model,
    service_name,
    description,
    customer_control_level
)
SELECT
    provider_id,
    'IaaS',
    'Virtual Compute',
    'Virtual machines, networking and storage',
    'HIGH'
FROM cloud_providers
WHERE provider_name = 'ExampleCloud';

INSERT INTO cloud_services (
    provider_id,
    model,
    service_name,
    description,
    customer_control_level
)
SELECT
    provider_id,
    'PaaS',
    'Managed Application Runtime',
    'Managed application deployment and runtime',
    'MEDIUM'
FROM cloud_providers
WHERE provider_name = 'ExampleCloud';

INSERT INTO cloud_services (
    provider_id,
    model,
    service_name,
    description,
    customer_control_level
)
SELECT
    provider_id,
    'SaaS',
    'Business Software Suite',
    'Subscription-based enterprise software',
    'LOW'
FROM cloud_providers
WHERE provider_name = 'ExampleCloud';

-- ------------------------------------------------------------
-- RESPONSIBILITY MATRIX DATA
-- ------------------------------------------------------------

INSERT INTO responsibility_rules (
    model,
    component_name,
    responsible_party,
    explanation
)
VALUES
('IaaS', 'Physical data center', 'PROVIDER',
 'Provider manages physical facilities.'),
('IaaS', 'Physical networking', 'PROVIDER',
 'Provider manages physical network infrastructure.'),
('IaaS', 'Virtualization', 'PROVIDER',
 'Provider manages the virtualization layer.'),
('IaaS', 'Operating system', 'CUSTOMER',
 'Customer manages the guest operating system.'),
('IaaS', 'Middleware', 'CUSTOMER',
 'Customer manages middleware.'),
('IaaS', 'Application', 'CUSTOMER',
 'Customer manages application software.'),
('IaaS', 'Data', 'CUSTOMER',
 'Customer manages application data.'),

('PaaS', 'Physical data center', 'PROVIDER',
 'Provider manages facilities.'),
('PaaS', 'Operating system', 'PROVIDER',
 'Provider manages the operating system.'),
('PaaS', 'Middleware', 'PROVIDER',
 'Provider manages platform middleware.'),
('PaaS', 'Application runtime', 'PROVIDER',
 'Provider manages the application runtime.'),
('PaaS', 'Application', 'CUSTOMER',
 'Customer develops and configures applications.'),
('PaaS', 'Data', 'CUSTOMER',
 'Customer remains responsible for application data.'),
('PaaS', 'Identity configuration', 'SHARED',
 'Provider and customer have distinct identity responsibilities.'),

('SaaS', 'Physical data center', 'PROVIDER',
 'Provider manages physical facilities.'),
('SaaS', 'Operating system', 'PROVIDER',
 'Provider manages the operating system.'),
('SaaS', 'Application', 'PROVIDER',
 'Provider operates the application.'),
('SaaS', 'Data protection', 'SHARED',
 'Customer and provider have distinct data protection duties.'),
('SaaS', 'Identity configuration', 'SHARED',
 'Provider supplies controls while customer manages access settings.');

-- ------------------------------------------------------------
-- PRICING DATA
-- ------------------------------------------------------------

INSERT INTO service_pricing (
    service_id,
    cpu_hourly_rate,
    memory_gb_hourly_rate,
    storage_gb_monthly_rate
)
SELECT
    service_id,
    0.05,
    0.006,
    0.12
FROM cloud_services
WHERE service_name = 'Virtual Compute';

INSERT INTO service_pricing (
    service_id,
    cpu_hourly_rate,
    memory_gb_hourly_rate,
    storage_gb_monthly_rate
)
SELECT
    service_id,
    0.06,
    0.008,
    0.15
FROM cloud_services
WHERE service_name = 'Managed Application Runtime';

INSERT INTO service_pricing (
    service_id,
    cpu_hourly_rate,
    memory_gb_hourly_rate,
    storage_gb_monthly_rate
)
SELECT
    service_id,
    0.03,
    0.004,
    0.10
FROM cloud_services
WHERE service_name = 'Business Software Suite';

-- ------------------------------------------------------------
-- PROVISIONING TRANSACTION
-- ------------------------------------------------------------

CALL provision_cloud_resource(
    (SELECT tenant_id FROM tenants
     WHERE tenant_name = 'Production'
     LIMIT 1),
    (SELECT service_id FROM cloud_services
     WHERE service_name = 'Virtual Compute'),
    (SELECT region_id FROM cloud_regions
     WHERE region_code = 'ap-south-1'
     LIMIT 1),
    'production-web-server',
    'PRODUCTION',
    4,
    16,
    200,
    200,
    TRUE,
    TRUE,
    TRUE,
    FALSE
);

CALL provision_cloud_resource(
    (SELECT tenant_id FROM tenants
     WHERE tenant_name = 'Production'
     LIMIT 1),
    (SELECT service_id FROM cloud_services
     WHERE service_name = 'Managed Application Runtime'),
    (SELECT region_id FROM cloud_regions
     WHERE region_code = 'ap-south-1'
     LIMIT 1),
    'production-application',
    'PRODUCTION',
    2,
    8,
    100,
    180,
    TRUE,
    TRUE,
    TRUE,
    FALSE
);

CALL provision_cloud_resource(
    (SELECT tenant_id FROM tenants
     WHERE tenant_name = 'Business Applications'
     LIMIT 1),
    (SELECT service_id FROM cloud_services
     WHERE service_name = 'Business Software Suite'),
    (SELECT region_id FROM cloud_regions
     WHERE region_code = 'eu-west-1'
     LIMIT 1),
    'enterprise-business-software',
    'PRODUCTION',
    1,
    4,
    50,
    150,
    TRUE,
    TRUE,
    TRUE,
    FALSE
);

-- ------------------------------------------------------------
-- SAMPLE RESOURCE TAGS
-- ------------------------------------------------------------

INSERT INTO resource_tags (
    resource_id,
    tag_key,
    tag_value
)
SELECT
    resource_id,
    'department',
    'engineering'
FROM cloud_resources
WHERE resource_name = 'production-web-server';

INSERT INTO resource_tags (
    resource_id,
    tag_key,
    tag_value
)
SELECT
    resource_id,
    'classification',
    'production'
FROM cloud_resources
WHERE resource_name = 'production-web-server';

-- ------------------------------------------------------------
-- SECURITY ASSESSMENT DATA
-- ------------------------------------------------------------

INSERT INTO security_assessments (
    resource_id,
    status,
    encryption_passed,
    mfa_passed,
    backup_passed,
    network_passed,
    findings
)
SELECT
    resource_id,
    'COMPLIANT',
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    '[]'::JSONB
FROM cloud_resources
WHERE resource_name = 'production-web-server';

-- ------------------------------------------------------------
-- USAGE MONITORING DATA
-- ------------------------------------------------------------

INSERT INTO resource_usage (
    resource_id,
    cpu_utilization,
    memory_utilization,
    storage_utilization,
    network_inbound_mb,
    network_outbound_mb
)
SELECT
    resource_id,
    65.50,
    72.00,
    48.00,
    1250,
    980
FROM cloud_resources
WHERE resource_name = 'production-web-server';

INSERT INTO resource_usage (
    resource_id,
    cpu_utilization,
    memory_utilization,
    storage_utilization,
    network_inbound_mb,
    network_outbound_mb
)
SELECT
    resource_id,
    92.00,
    88.00,
    75.00,
    2100,
    1900
FROM cloud_resources
WHERE resource_name = 'production-application';

-- ------------------------------------------------------------
-- REPORT 1: RESOURCE RETRIEVAL
-- ------------------------------------------------------------

SELECT
    resource_id,
    resource_name,
    model,
    state,
    cpu_cores,
    memory_gb,
    storage_gb
FROM cloud_resources r
JOIN cloud_services s USING(service_id)
ORDER BY resource_id;

-- ------------------------------------------------------------
-- REPORT 2: COST BY SERVICE MODEL
-- ------------------------------------------------------------

SELECT *
FROM cloud_model_summary
ORDER BY model;

-- ------------------------------------------------------------
-- REPORT 3: TENANT BUDGET EVALUATION
-- ------------------------------------------------------------

SELECT
    tenant_name,
    monthly_budget,
    projected_cost,
    remaining_budget,
    CASE
        WHEN projected_cost > monthly_budget THEN 'EXCEEDED'
        WHEN projected_cost >= monthly_budget * 0.80 THEN 'WARNING'
        ELSE 'WITHIN_BUDGET'
    END AS budget_status
FROM tenant_cost_summary
ORDER BY tenant_name;

-- ------------------------------------------------------------
-- REPORT 4: SECURITY CONTROL VALIDATION
-- ------------------------------------------------------------

SELECT
    r.resource_name,
    checks.control_name,
    checks.passed
FROM cloud_resources r
CROSS JOIN LATERAL
    evaluate_resource_security(r.resource_id) checks
ORDER BY r.resource_name, checks.control_name;

-- ------------------------------------------------------------
-- REPORT 5: RESPONSIBILITY EVALUATION
-- ------------------------------------------------------------

SELECT
    model,
    component_name,
    responsible_party,
    explanation
FROM responsibility_rules
ORDER BY model, component_name;

-- ------------------------------------------------------------
-- REPORT 6: RESOURCE UTILIZATION AGGREGATION
-- ------------------------------------------------------------

SELECT
    r.resource_name,
    ROUND(AVG(u.cpu_utilization), 2) AS average_cpu,
    ROUND(AVG(u.memory_utilization), 2) AS average_memory,
    ROUND(AVG(u.storage_utilization), 2) AS average_storage,
    SUM(u.network_inbound_mb) AS inbound_mb,
    SUM(u.network_outbound_mb) AS outbound_mb
FROM cloud_resources r
JOIN resource_usage u
    ON u.resource_id = r.resource_id
GROUP BY r.resource_id, r.resource_name;

-- ------------------------------------------------------------
-- REPORT 7: HIGH UTILIZATION DETECTION
-- ------------------------------------------------------------

SELECT
    r.resource_name,
    u.cpu_utilization,
    u.memory_utilization
FROM resource_usage u
JOIN cloud_resources r
    ON r.resource_id = u.resource_id
WHERE u.cpu_utilization >= 85
   OR u.memory_utilization >= 85;

-- ------------------------------------------------------------
-- REPORT 8: CTE-BASED MODEL COMPARISON
-- ------------------------------------------------------------

WITH model_costs AS (
    SELECT
        s.model,
        SUM(calculate_resource_cost(r.resource_id)) AS total_cost,
        COUNT(r.resource_id) AS resource_count
    FROM cloud_services s
    LEFT JOIN cloud_resources r
        ON r.service_id = s.service_id
       AND r.state NOT IN ('TERMINATED', 'FAILED')
    GROUP BY s.model
)
SELECT
    model,
    resource_count,
    ROUND(COALESCE(total_cost, 0), 2) AS total_cost,
    CASE
        WHEN resource_count = 0 THEN 'NO RESOURCES'
        ELSE 'ACTIVE'
    END AS service_status
FROM model_costs
ORDER BY model;

-- ------------------------------------------------------------
-- REPORT 9: AUDIT TRAIL
-- ------------------------------------------------------------

SELECT
    event_id,
    resource_id,
    tenant_id,
    actor,
    action,
    event_details,
    occurred_at
FROM cloud_audit_events
ORDER BY occurred_at DESC;

-- ------------------------------------------------------------
-- REPORT 10: SHARED RESPONSIBILITY BY MODEL
-- ------------------------------------------------------------

SELECT
    model,
    responsible_party,
    COUNT(*) AS component_count
FROM responsibility_rules
GROUP BY model, responsible_party
ORDER BY model, responsible_party;

-- ------------------------------------------------------------
-- REPORT 11: SECURITY FAILURE IDENTIFICATION
-- ------------------------------------------------------------

SELECT
    resource_id,
    resource_name,
    encryption_enabled,
    mfa_enabled,
    backup_enabled,
    public_access
FROM cloud_resources
WHERE NOT encryption_enabled
   OR NOT mfa_enabled
   OR public_access
   OR (
       environment = 'PRODUCTION'
       AND NOT backup_enabled
   );

-- ------------------------------------------------------------
-- EXAMPLE LIFECYCLE OPERATION
--
-- A resource can be stopped and restarted only through
-- valid state transitions.
-- ------------------------------------------------------------

DO $$
DECLARE
    v_resource_id BIGINT;
BEGIN
    SELECT resource_id
    INTO v_resource_id
    FROM cloud_resources
    WHERE resource_name = 'production-web-server';

    UPDATE cloud_resources
    SET state = 'STOPPED'
    WHERE resource_id = v_resource_id
      AND state = 'RUNNING';

    UPDATE cloud_resources
    SET state = 'RUNNING'
    WHERE resource_id = v_resource_id
      AND state = 'STOPPED';
END;
$$;

COMMIT;
