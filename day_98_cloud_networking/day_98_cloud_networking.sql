/*
 * CLOUD NETWORKING MANAGEMENT DATABASE
 *
 * PostgreSQL 15+
 *
 * Domain:
 *   VPCs
 *   Subnets
 *   Route tables
 *   Routes
 *   Internet gateways
 *   NAT gateways
 *   Peering gateways
 *   Network instances
 *   Network change requests
 *   Governance approvals
 *   Traffic evaluations
 *   Audit events
 *
 * The script is designed to run repeatedly.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS cloud_network;

SET search_path TO cloud_network, public;

-- ============================================================
-- ENUMERATED DOMAIN TYPES
-- ============================================================

DO $$
BEGIN
    CREATE TYPE gateway_type AS ENUM (
        'INTERNET',
        'NAT',
        'PEERING',
        'LOCAL'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    CREATE TYPE subnet_type AS ENUM (
        'PUBLIC',
        'PRIVATE'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    CREATE TYPE gateway_status AS ENUM (
        'AVAILABLE',
        'UNAVAILABLE'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    CREATE TYPE change_status AS ENUM (
        'REQUESTED',
        'APPROVED',
        'REJECTED',
        'APPLIED'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
    CREATE TYPE traffic_status AS ENUM (
        'ALLOWED',
        'DENIED'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- ============================================================
-- REPOSITORY OF NETWORK IDENTITIES
-- ============================================================

CREATE TABLE IF NOT EXISTS network_operators (
    operator_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(80) NOT NULL UNIQUE,
    role_name VARCHAR(40) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_operator_role CHECK (
        role_name IN (
            'NETWORK_ADMIN',
            'SECURITY_REVIEWER',
            'CLOUD_OPERATOR',
            'AUDITOR',
            'READ_ONLY'
        )
    )
);

CREATE TABLE IF NOT EXISTS vpcs (
    vpc_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vpc_name VARCHAR(100) NOT NULL UNIQUE,
    cidr CIDR NOT NULL,
    region VARCHAR(40) NOT NULL,
    environment VARCHAR(30) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_vpc_environment CHECK (
        environment IN ('DEVELOPMENT', 'STAGING', 'PRODUCTION')
    ),

    CONSTRAINT valid_vpc_prefix CHECK (
        masklen(cidr) BETWEEN 8 AND 28
    )
);

CREATE TABLE IF NOT EXISTS route_tables (
    route_table_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vpc_id BIGINT NOT NULL REFERENCES vpcs(vpc_id),
    table_name VARCHAR(100) NOT NULL,
    is_main BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (vpc_id, table_name),
    UNIQUE (route_table_id, vpc_id)
);

CREATE TABLE IF NOT EXISTS gateways (
    gateway_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vpc_id BIGINT NOT NULL REFERENCES vpcs(vpc_id),
    gateway_name VARCHAR(100) NOT NULL,
    gateway_kind gateway_type NOT NULL,
    status gateway_status NOT NULL DEFAULT 'AVAILABLE',
    subnet_id BIGINT,
    public_ip INET,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (vpc_id, gateway_name),

    CONSTRAINT gateway_public_ip_version CHECK (
        public_ip IS NULL OR family(public_ip) = 4
    ),

    CONSTRAINT nat_requires_subnet CHECK (
        gateway_kind <> 'NAT' OR subnet_id IS NOT NULL
    ),

    UNIQUE (gateway_id, vpc_id)
);

CREATE TABLE IF NOT EXISTS subnets (
    subnet_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vpc_id BIGINT NOT NULL REFERENCES vpcs(vpc_id),
    subnet_name VARCHAR(100) NOT NULL,
    cidr CIDR NOT NULL,
    subnet_kind subnet_type NOT NULL,
    availability_zone VARCHAR(50) NOT NULL,
    route_table_id BIGINT NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (vpc_id, subnet_name),
    UNIQUE (subnet_id, vpc_id),

    FOREIGN KEY (route_table_id, vpc_id)
        REFERENCES route_tables(route_table_id, vpc_id),

    CONSTRAINT subnet_ipv4 CHECK (
        family(network(cidr)) = 4
    )
);

-- NAT gateway references must point to a subnet in the same VPC.
ALTER TABLE gateways
    DROP CONSTRAINT IF EXISTS gateways_subnet_vpc_fk;

ALTER TABLE gateways
    ADD CONSTRAINT gateways_subnet_vpc_fk
    FOREIGN KEY (subnet_id, vpc_id)
    REFERENCES subnets(subnet_id, vpc_id);

-- ============================================================
-- ROUTING AND INSTANCE DATA
-- ============================================================

CREATE TABLE IF NOT EXISTS routes (
    route_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    route_table_id BIGINT NOT NULL REFERENCES route_tables(route_table_id),
    destination CIDR NOT NULL,
    target_kind gateway_type NOT NULL,
    gateway_id BIGINT,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (route_table_id, destination),

    CONSTRAINT route_target_consistency CHECK (
        (target_kind = 'LOCAL' AND gateway_id IS NULL)
        OR
        (target_kind <> 'LOCAL' AND gateway_id IS NOT NULL)
    ),

    FOREIGN KEY (gateway_id)
        REFERENCES gateways(gateway_id)
);

CREATE TABLE IF NOT EXISTS network_instances (
    instance_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    subnet_id BIGINT NOT NULL REFERENCES subnets(subnet_id),
    instance_name VARCHAR(100) NOT NULL,
    private_ip INET NOT NULL,
    public_ip INET,
    instance_state VARCHAR(20) NOT NULL DEFAULT 'RUNNING',
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (subnet_id, instance_name),
    UNIQUE (private_ip),

    CONSTRAINT valid_instance_state CHECK (
        instance_state IN ('RUNNING', 'STOPPED', 'TERMINATED')
    ),

    CONSTRAINT private_ipv4_only CHECK (
        family(private_ip) = 4
    ),

    CONSTRAINT public_ipv4_only CHECK (
        public_ip IS NULL OR family(public_ip) = 4
    )
);

-- ============================================================
-- GOVERNANCE AND CHANGE MANAGEMENT
-- ============================================================

CREATE TABLE IF NOT EXISTS network_changes (
    change_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vpc_id BIGINT NOT NULL REFERENCES vpcs(vpc_id),
    requested_by BIGINT NOT NULL REFERENCES network_operators(operator_id),
    description TEXT NOT NULL,
    status change_status NOT NULL DEFAULT 'REQUESTED',
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT nonempty_change_description CHECK (
        length(trim(description)) >= 10
    )
);

CREATE TABLE IF NOT EXISTS change_approvals (
    approval_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    change_id BIGINT NOT NULL REFERENCES network_changes(change_id),
    reviewer_id BIGINT NOT NULL REFERENCES network_operators(operator_id),
    decision VARCHAR(20) NOT NULL,
    comments TEXT,
    reviewed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE (change_id, reviewer_id),

    CONSTRAINT valid_approval_decision CHECK (
        decision IN ('APPROVED', 'REJECTED')
    )
);

CREATE TABLE IF NOT EXISTS traffic_evaluations (
    evaluation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    instance_id BIGINT REFERENCES network_instances(instance_id),
    source_ip INET NOT NULL,
    destination_ip INET NOT NULL,
    result traffic_status NOT NULL,
    matched_route_id BIGINT REFERENCES routes(route_id),
    reason TEXT NOT NULL,
    evaluated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS network_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    operator_id BIGINT REFERENCES network_operators(operator_id),
    action VARCHAR(100) NOT NULL,
    resource_type VARCHAR(60) NOT NULL,
    resource_id BIGINT,
    details JSONB NOT NULL DEFAULT '{}'::JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ============================================================
-- PERFORMANCE INDEXES
-- ============================================================

CREATE INDEX IF NOT EXISTS idx_vpcs_region
    ON vpcs(region);

CREATE INDEX IF NOT EXISTS idx_subnets_vpc
    ON subnets(vpc_id);

CREATE INDEX IF NOT EXISTS idx_subnets_route_table
    ON subnets(route_table_id);

CREATE INDEX IF NOT EXISTS idx_routes_table_active
    ON routes(route_table_id, active);

CREATE INDEX IF NOT EXISTS idx_gateways_vpc_status
    ON gateways(vpc_id, status);

CREATE INDEX IF NOT EXISTS idx_instances_subnet
    ON network_instances(subnet_id);

CREATE INDEX IF NOT EXISTS idx_changes_status
    ON network_changes(status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_approvals_change
    ON change_approvals(change_id);

CREATE INDEX IF NOT EXISTS idx_audit_created
    ON network_audit(created_at DESC);

CREATE INDEX IF NOT EXISTS idx_traffic_destination
    ON traffic_evaluations(destination_ip);

CREATE INDEX IF NOT EXISTS idx_routes_destination_gist
    ON routes USING GIST(destination inet_ops);

-- ============================================================
-- SUBNET INTEGRITY TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION validate_subnet_configuration()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    parent_network CIDR;
BEGIN
    SELECT cidr
    INTO parent_network
    FROM vpcs
    WHERE vpc_id = NEW.vpc_id
      AND enabled = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'VPC does not exist or is disabled';
    END IF;

    IF family(network(NEW.cidr)) <> family(network(parent_network)) THEN
        RAISE EXCEPTION 'Subnet IP version differs from VPC';
    END IF;

    IF NOT (NEW.cidr <<= parent_network) THEN
        RAISE EXCEPTION 'Subnet CIDR must be contained in VPC CIDR';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM subnets s
        WHERE s.vpc_id = NEW.vpc_id
          AND s.subnet_id <> COALESCE(NEW.subnet_id, -1)
          AND s.enabled = TRUE
          AND s.cidr && NEW.cidr
    ) THEN
        RAISE EXCEPTION 'Subnet CIDR overlaps another active subnet';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_subnet
ON subnets;

CREATE TRIGGER trg_validate_subnet
BEFORE INSERT OR UPDATE OF cidr, vpc_id, enabled
ON subnets
FOR EACH ROW
EXECUTE FUNCTION validate_subnet_configuration();

-- ============================================================
-- INSTANCE ADDRESS VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_instance_address()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    subnet_network CIDR;
    subnet_enabled BOOLEAN;
BEGIN
    SELECT cidr, enabled
    INTO subnet_network, subnet_enabled
    FROM subnets
    WHERE subnet_id = NEW.subnet_id
    FOR SHARE;

    IF NOT FOUND OR NOT subnet_enabled THEN
        RAISE EXCEPTION 'Instance subnet is missing or disabled';
    END IF;

    IF NOT (NEW.private_ip <<= subnet_network) THEN
        RAISE EXCEPTION 'Private IP is outside subnet CIDR';
    END IF;

    IF NEW.private_ip = network(subnet_network)::INET THEN
        RAISE EXCEPTION 'Network address cannot be assigned';
    END IF;

    IF NEW.private_ip = broadcast(subnet_network)::INET THEN
        RAISE EXCEPTION 'Broadcast address cannot be assigned';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_instance
ON network_instances;

CREATE TRIGGER trg_validate_instance
BEFORE INSERT OR UPDATE OF subnet_id, private_ip
ON network_instances
FOR EACH ROW
EXECUTE FUNCTION validate_instance_address();

-- ============================================================
-- GATEWAY ROUTE VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_gateway_route()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    gateway_record gateways%ROWTYPE;
    table_vpc BIGINT;
BEGIN
    SELECT vpc_id
    INTO table_vpc
    FROM route_tables
    WHERE route_table_id = NEW.route_table_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Route table does not exist';
    END IF;

    IF NEW.target_kind = 'LOCAL' THEN
        IF NEW.gateway_id IS NOT NULL THEN
            RAISE EXCEPTION 'Local route cannot reference a gateway';
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM vpcs
            WHERE vpc_id = table_vpc
              AND NEW.destination <<= cidr
        ) THEN
            RAISE EXCEPTION 'Local route must be inside VPC CIDR';
        END IF;

        RETURN NEW;
    END IF;

    SELECT *
    INTO gateway_record
    FROM gateways
    WHERE gateway_id = NEW.gateway_id
      AND vpc_id = table_vpc;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Gateway must belong to route table VPC';
    END IF;

    IF gateway_record.gateway_kind <> NEW.target_kind THEN
        RAISE EXCEPTION 'Route target type does not match gateway';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_gateway_route
ON routes;

CREATE TRIGGER trg_validate_gateway_route
BEFORE INSERT OR UPDATE
ON routes
FOR EACH ROW
EXECUTE FUNCTION validate_gateway_route();

-- ============================================================
-- CHANGE APPROVAL SECURITY
-- ============================================================

CREATE OR REPLACE FUNCTION validate_change_approval()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    requester BIGINT;
    reviewer_role VARCHAR(40);
    reviewer_active BOOLEAN;
BEGIN
    SELECT requested_by
    INTO requester
    FROM network_changes
    WHERE change_id = NEW.change_id
      AND status = 'REQUESTED'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Only requested changes can be reviewed';
    END IF;

    IF requester = NEW.reviewer_id THEN
        RAISE EXCEPTION 'Requester cannot approve own change';
    END IF;

    SELECT role_name, active
    INTO reviewer_role, reviewer_active
    FROM network_operators
    WHERE operator_id = NEW.reviewer_id;

    IF NOT FOUND OR NOT reviewer_active THEN
        RAISE EXCEPTION 'Reviewer is missing or inactive';
    END IF;

    IF reviewer_role NOT IN ('SECURITY_REVIEWER', 'NETWORK_ADMIN') THEN
        RAISE EXCEPTION 'Reviewer lacks approval privileges';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_change_approval
ON change_approvals;

CREATE TRIGGER trg_validate_change_approval
BEFORE INSERT
ON change_approvals
FOR EACH ROW
EXECUTE FUNCTION validate_change_approval();

CREATE OR REPLACE FUNCTION synchronize_change_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE network_changes
    SET status = CASE
        WHEN NEW.decision = 'APPROVED' THEN 'APPROVED'::change_status
        ELSE 'REJECTED'::change_status
    END,
    updated_at = CURRENT_TIMESTAMP
    WHERE change_id = NEW.change_id
      AND status = 'REQUESTED';

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_synchronize_change_status
ON change_approvals;

CREATE TRIGGER trg_synchronize_change_status
AFTER INSERT
ON change_approvals
FOR EACH ROW
EXECUTE FUNCTION synchronize_change_status();

-- ============================================================
-- ROUTE RESOLUTION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION resolve_route(
    p_route_table_id BIGINT,
    p_destination INET
)
RETURNS TABLE (
    matched_route_id BIGINT,
    destination CIDR,
    target_kind gateway_type,
    gateway_id BIGINT
)
LANGUAGE SQL
STABLE
AS $$
    SELECT
        r.route_id,
        r.destination,
        r.target_kind,
        r.gateway_id
    FROM routes r
    WHERE r.route_table_id = p_route_table_id
      AND r.active = TRUE
      AND p_destination <<= r.destination
    ORDER BY masklen(r.destination) DESC
    LIMIT 1;
$$;

-- ============================================================
-- NETWORK REACHABILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_traffic(
    p_source INET,
    p_destination INET
)
RETURNS TABLE (
    result traffic_status,
    matched_route_id BIGINT,
    reason TEXT,
    route_path TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    source_subnet subnets%ROWTYPE;
    matched routes%ROWTYPE;
    gateway_record gateways%ROWTYPE;
    nat_subnet subnets%ROWTYPE;
    nat_route routes%ROWTYPE;
    internet_gateway gateways%ROWTYPE;
BEGIN
    IF family(p_source) <> family(p_destination) THEN
        RETURN QUERY SELECT
            'DENIED'::traffic_status,
            NULL::BIGINT,
            'Source and destination IP versions differ',
            'None';
        RETURN;
    END IF;

    SELECT s.*
    INTO source_subnet
    FROM subnets s
    WHERE p_source <<= s.cidr
      AND s.enabled = TRUE
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN QUERY SELECT
            'DENIED'::traffic_status,
            NULL::BIGINT,
            'Source does not belong to an enabled VPC subnet',
            'None';
        RETURN;
    END IF;

    SELECT r.*
    INTO matched
    FROM routes r
    WHERE r.route_table_id = source_subnet.route_table_id
      AND r.active = TRUE
      AND p_destination <<= r.destination
    ORDER BY masklen(r.destination) DESC
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN QUERY SELECT
            'DENIED'::traffic_status,
            NULL::BIGINT,
            'No matching route',
            'None';
        RETURN;
    END IF;

    IF matched.target_kind = 'LOCAL' THEN
        RETURN QUERY SELECT
            'ALLOWED'::traffic_status,
            matched.route_id,
            'VPC internal route',
            'Local VPC routing';
        RETURN;
    END IF;

    SELECT g.*
    INTO gateway_record
    FROM gateways g
    WHERE g.gateway_id = matched.gateway_id;

    IF NOT FOUND OR gateway_record.status <> 'AVAILABLE' THEN
        RETURN QUERY SELECT
            'DENIED'::traffic_status,
            matched.route_id,
            'Gateway missing or unavailable',
            'None';
        RETURN;
    END IF;

    IF matched.target_kind = 'INTERNET' THEN
        IF source_subnet.subnet_kind <> 'PUBLIC' THEN
            RETURN QUERY SELECT
                'DENIED'::traffic_status,
                matched.route_id,
                'Internet gateway route requires public subnet',
                'None';
            RETURN;
        END IF;

        RETURN QUERY SELECT
            'ALLOWED'::traffic_status,
            matched.route_id,
            'Internet gateway route available',
            'Public subnet -> Internet gateway';
        RETURN;
    END IF;

    IF matched.target_kind = 'NAT' THEN
        IF source_subnet.subnet_kind <> 'PRIVATE' THEN
            RETURN QUERY SELECT
                'DENIED'::traffic_status,
                matched.route_id,
                'NAT route requires private subnet',
                'None';
            RETURN;
        END IF;

        SELECT s.*
        INTO nat_subnet
        FROM subnets s
        WHERE s.subnet_id = gateway_record.subnet_id
          AND s.enabled = TRUE;

        IF NOT FOUND OR nat_subnet.subnet_kind <> 'PUBLIC' THEN
            RETURN QUERY SELECT
                'DENIED'::traffic_status,
                matched.route_id,
                'NAT gateway must be in an enabled public subnet',
                'None';
            RETURN;
        END IF;

        SELECT r.*
        INTO nat_route
        FROM routes r
        WHERE r.route_table_id = nat_subnet.route_table_id
          AND r.active = TRUE
          AND p_destination <<= r.destination
        ORDER BY masklen(r.destination) DESC
        LIMIT 1;

        IF NOT FOUND OR nat_route.target_kind <> 'INTERNET' THEN
            RETURN QUERY SELECT
                'DENIED'::traffic_status,
                matched.route_id,
                'NAT gateway has no matching internet route',
                'None';
            RETURN;
        END IF;

        SELECT g.*
        INTO internet_gateway
        FROM gateways g
        WHERE g.gateway_id = nat_route.gateway_id
          AND g.gateway_kind = 'INTERNET'
          AND g.status = 'AVAILABLE';

        IF NOT FOUND THEN
            RETURN QUERY SELECT
                'DENIED'::traffic_status,
                matched.route_id,
                'Internet gateway unavailable',
                'None';
            RETURN;
        END IF;

        RETURN QUERY SELECT
            'ALLOWED'::traffic_status,
            matched.route_id,
            'Private outbound NAT route available',
            'Private subnet -> NAT gateway -> Internet gateway';

        RETURN;
    END IF;

    RETURN QUERY SELECT
        'DENIED'::traffic_status,
        matched.route_id,
        'Gateway type requires additional routing evaluation',
        'None';
END;
$$;

-- ============================================================
-- AUDIT LOGGING
-- ============================================================

CREATE OR REPLACE FUNCTION audit_network_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO network_audit (
        action,
        resource_type,
        resource_id,
        details
    )
    VALUES (
        TG_OP,
        TG_TABLE_NAME,
        CASE
            WHEN TG_OP = 'DELETE' THEN OLD.vpc_id
            ELSE NEW.vpc_id
        END,
        jsonb_build_object(
            'timestamp', CURRENT_TIMESTAMP,
            'operation', TG_OP
        )
    );

    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_vpcs ON vpcs;

CREATE TRIGGER trg_audit_vpcs
AFTER INSERT OR UPDATE OR DELETE
ON vpcs
FOR EACH ROW
EXECUTE FUNCTION audit_network_change();

-- ============================================================
-- VIEWS
-- ============================================================

CREATE OR REPLACE VIEW v_network_inventory AS
SELECT
    v.vpc_name,
    v.cidr AS vpc_cidr,
    v.region,
    v.environment,
    s.subnet_name,
    s.cidr AS subnet_cidr,
    s.subnet_kind,
    s.availability_zone,
    rt.table_name AS route_table,
    s.enabled
FROM vpcs v
JOIN subnets s ON s.vpc_id = v.vpc_id
JOIN route_tables rt ON rt.route_table_id = s.route_table_id;

CREATE OR REPLACE VIEW v_gateway_health AS
SELECT
    v.vpc_name,
    g.gateway_name,
    g.gateway_kind,
    g.status,
    s.subnet_name AS gateway_subnet
FROM gateways g
JOIN vpcs v ON v.vpc_id = g.vpc_id
LEFT JOIN subnets s ON s.subnet_id = g.subnet_id;

CREATE OR REPLACE VIEW v_network_instance_inventory AS
SELECT
    v.vpc_name,
    s.subnet_name,
    s.subnet_kind,
    i.instance_name,
    i.private_ip,
    i.public_ip,
    i.instance_state
FROM network_instances i
JOIN subnets s ON s.subnet_id = i.subnet_id
JOIN vpcs v ON v.vpc_id = s.vpc_id;

-- ============================================================
-- STORED PROCEDURE: APPLY APPROVED CHANGE
-- ============================================================

CREATE OR REPLACE PROCEDURE apply_network_change(
    p_change_id BIGINT,
    p_operator_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    current_status change_status;
    operator_role VARCHAR(40);
    operator_active BOOLEAN;
BEGIN
    SELECT role_name, active
    INTO operator_role, operator_active
    FROM network_operators
    WHERE operator_id = p_operator_id
    FOR UPDATE;

    IF NOT FOUND OR NOT operator_active THEN
        RAISE EXCEPTION 'Operator missing or inactive';
    END IF;

    IF operator_role NOT IN ('NETWORK_ADMIN', 'CLOUD_OPERATOR') THEN
        RAISE EXCEPTION 'Operator cannot apply network changes';
    END IF;

    SELECT status
    INTO current_status
    FROM network_changes
    WHERE change_id = p_change_id
    FOR UPDATE;

    IF NOT FOUND OR current_status <> 'APPROVED' THEN
        RAISE EXCEPTION 'Change must be approved before application';
    END IF;

    UPDATE network_changes
    SET status = 'APPLIED',
        updated_at = CURRENT_TIMESTAMP
    WHERE change_id = p_change_id;

    INSERT INTO network_audit (
        operator_id,
        action,
        resource_type,
        resource_id,
        details
    )
    VALUES (
        p_operator_id,
        'CHANGE_APPLIED',
        'network_changes',
        p_change_id,
        jsonb_build_object('status', 'APPLIED')
    );
END;
$$;

-- ============================================================
-- SAMPLE DATA
-- ============================================================

INSERT INTO network_operators (username, role_name)
VALUES
    ('network-admin', 'NETWORK_ADMIN'),
    ('security-reviewer', 'SECURITY_REVIEWER'),
    ('cloud-operator', 'CLOUD_OPERATOR'),
    ('auditor', 'AUDITOR'),
    ('readonly-user', 'READ_ONLY')
ON CONFLICT (username) DO NOTHING;

INSERT INTO vpcs (
    vpc_name,
    cidr,
    region,
    environment
)
VALUES (
    'production-vpc',
    '10.0.0.0/16',
    'ap-south-1',
    'PRODUCTION'
)
ON CONFLICT (vpc_name) DO NOTHING;

INSERT INTO route_tables (vpc_id, table_name, is_main)
SELECT vpc_id, 'public-route-table', FALSE
FROM vpcs
WHERE vpc_name = 'production-vpc'
ON CONFLICT (vpc_id, table_name) DO NOTHING;

INSERT INTO route_tables (vpc_id, table_name, is_main)
SELECT vpc_id, 'private-route-table', TRUE
FROM vpcs
WHERE vpc_name = 'production-vpc'
ON CONFLICT (vpc_id, table_name) DO NOTHING;

INSERT INTO subnets (
    vpc_id,
    subnet_name,
    cidr,
    subnet_kind,
    availability_zone,
    route_table_id
)
SELECT
    v.vpc_id,
    'public-subnet-a',
    '10.0.1.0/24',
    'PUBLIC',
    'ap-south-1a',
    rt.route_table_id
FROM vpcs v
JOIN route_tables rt
    ON rt.vpc_id = v.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND rt.table_name = 'public-route-table'
ON CONFLICT (vpc_id, subnet_name) DO NOTHING;

INSERT INTO subnets (
    vpc_id,
    subnet_name,
    cidr,
    subnet_kind,
    availability_zone,
    route_table_id
)
SELECT
    v.vpc_id,
    'private-subnet-a',
    '10.0.2.0/24',
    'PRIVATE',
    'ap-south-1a',
    rt.route_table_id
FROM vpcs v
JOIN route_tables rt
    ON rt.vpc_id = v.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND rt.table_name = 'private-route-table'
ON CONFLICT (vpc_id, subnet_name) DO NOTHING;

INSERT INTO gateways (
    vpc_id,
    gateway_name,
    gateway_kind,
    status
)
SELECT vpc_id, 'production-igw', 'INTERNET', 'AVAILABLE'
FROM vpcs
WHERE vpc_name = 'production-vpc'
ON CONFLICT (vpc_id, gateway_name) DO NOTHING;

INSERT INTO gateways (
    vpc_id,
    gateway_name,
    gateway_kind,
    status,
    subnet_id
)
SELECT
    v.vpc_id,
    'production-nat',
    'NAT',
    'AVAILABLE',
    s.subnet_id
FROM vpcs v
JOIN subnets s
    ON s.vpc_id = v.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND s.subnet_name = 'public-subnet-a'
ON CONFLICT (vpc_id, gateway_name) DO NOTHING;

-- Local routes.
INSERT INTO routes (
    route_table_id,
    destination,
    target_kind
)
SELECT
    rt.route_table_id,
    '10.0.0.0/16',
    'LOCAL'
FROM route_tables rt
JOIN vpcs v ON v.vpc_id = rt.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND rt.table_name IN (
      'public-route-table',
      'private-route-table'
  )
ON CONFLICT (route_table_id, destination) DO NOTHING;

-- Public subnet internet route.
INSERT INTO routes (
    route_table_id,
    destination,
    target_kind,
    gateway_id
)
SELECT
    rt.route_table_id,
    '0.0.0.0/0',
    'INTERNET',
    g.gateway_id
FROM route_tables rt
JOIN vpcs v ON v.vpc_id = rt.vpc_id
JOIN gateways g ON g.vpc_id = v.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND rt.table_name = 'public-route-table'
  AND g.gateway_name = 'production-igw'
ON CONFLICT (route_table_id, destination) DO NOTHING;

-- Private subnet NAT route.
INSERT INTO routes (
    route_table_id,
    destination,
    target_kind,
    gateway_id
)
SELECT
    rt.route_table_id,
    '0.0.0.0/0',
    'NAT',
    g.gateway_id
FROM route_tables rt
JOIN vpcs v ON v.vpc_id = rt.vpc_id
JOIN gateways g ON g.vpc_id = v.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND rt.table_name = 'private-route-table'
  AND g.gateway_name = 'production-nat'
ON CONFLICT (route_table_id, destination) DO NOTHING;

-- Instances.
INSERT INTO network_instances (
    subnet_id,
    instance_name,
    private_ip,
    public_ip
)
SELECT
    s.subnet_id,
    'web-server-01',
    '10.0.1.10',
    '203.0.113.10'
FROM subnets s
JOIN vpcs v ON v.vpc_id = s.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND s.subnet_name = 'public-subnet-a'
ON CONFLICT (private_ip) DO NOTHING;

INSERT INTO network_instances (
    subnet_id,
    instance_name,
    private_ip
)
SELECT
    s.subnet_id,
    'application-server-01',
    '10.0.2.10'
FROM subnets s
JOIN vpcs v ON v.vpc_id = s.vpc_id
WHERE v.vpc_name = 'production-vpc'
  AND s.subnet_name = 'private-subnet-a'
ON CONFLICT (private_ip) DO NOTHING;

-- Change request.
INSERT INTO network_changes (
    vpc_id,
    requested_by,
    description
)
SELECT
    v.vpc_id,
    o.operator_id,
    'Add a redundant private application subnet'
FROM vpcs v
CROSS JOIN network_operators o
WHERE v.vpc_name = 'production-vpc'
  AND o.username = 'network-admin'
  AND NOT EXISTS (
      SELECT 1
      FROM network_changes nc
      WHERE nc.vpc_id = v.vpc_id
        AND nc.description =
            'Add a redundant private application subnet'
  );

-- Independent approval.
INSERT INTO change_approvals (
    change_id,
    reviewer_id,
    decision,
    comments
)
SELECT
    nc.change_id,
    reviewer.operator_id,
    'APPROVED',
    'CIDR allocation and network isolation reviewed.'
FROM network_changes nc
JOIN network_operators requester
    ON requester.operator_id = nc.requested_by
JOIN network_operators reviewer
    ON reviewer.username = 'security-reviewer'
WHERE nc.description =
    'Add a redundant private application subnet'
  AND nc.status = 'REQUESTED'
ON CONFLICT (change_id, reviewer_id) DO NOTHING;

COMMIT;

-- ============================================================
-- RETRIEVAL AND INVENTORY REPORTS
-- ============================================================

SELECT *
FROM v_network_inventory
ORDER BY vpc_name, subnet_name;

SELECT *
FROM v_gateway_health
ORDER BY vpc_name, gateway_name;

SELECT *
FROM v_network_instance_inventory
ORDER BY vpc_name, subnet_name;

-- ============================================================
-- LONGEST-PREFIX MATCHING DEMONSTRATION
-- ============================================================

WITH route_candidates AS (
    SELECT
        r.route_id,
        r.destination,
        r.target_kind,
        r.gateway_id,
        masklen(r.destination) AS prefix_length
    FROM routes r
    JOIN route_tables rt
        ON rt.route_table_id = r.route_table_id
    JOIN vpcs v
        ON v.vpc_id = rt.vpc_id
    WHERE v.vpc_name = 'production-vpc'
      AND rt.table_name = 'private-route-table'
      AND '8.8.8.8'::INET <<= r.destination
      AND r.active = TRUE
)
SELECT *
FROM route_candidates
ORDER BY prefix_length DESC
LIMIT 1;

-- ============================================================
-- TRAFFIC POLICY EVALUATION
-- ============================================================

SELECT *
FROM evaluate_traffic(
    '10.0.1.10',
    '8.8.8.8'
);

SELECT *
FROM evaluate_traffic(
    '10.0.2.10',
    '8.8.8.8'
);

SELECT *
FROM evaluate_traffic(
    '10.0.2.10',
    '10.0.1.10'
);

SELECT *
FROM evaluate_traffic(
    '192.168.1.10',
    '8.8.8.8'
);

-- ============================================================
-- TRAFFIC EVALUATION AUDIT RECORDS
-- ============================================================

INSERT INTO traffic_evaluations (
    instance_id,
    source_ip,
    destination_ip,
    result,
    matched_route_id,
    reason
)
SELECT
    i.instance_id,
    '10.0.2.10',
    '8.8.8.8',
    e.result,
    e.matched_route_id,
    e.reason
FROM network_instances i
CROSS JOIN LATERAL evaluate_traffic(
    '10.0.2.10',
    '8.8.8.8'
) e
WHERE i.instance_name = 'application-server-01'
ON CONFLICT DO NOTHING;

-- ============================================================
-- AGGREGATION AND GOVERNANCE REPORTING
-- ============================================================

SELECT
    v.environment,
    v.region,
    COUNT(DISTINCT v.vpc_id) AS vpc_count,
    COUNT(DISTINCT s.subnet_id) AS subnet_count,
    COUNT(i.instance_id) AS instance_count
FROM vpcs v
LEFT JOIN subnets s ON s.vpc_id = v.vpc_id
LEFT JOIN network_instances i ON i.subnet_id = s.subnet_id
GROUP BY v.environment, v.region
ORDER BY v.region, v.environment;

SELECT
    g.gateway_kind,
    g.status,
    COUNT(*) AS gateway_count
FROM gateways g
GROUP BY g.gateway_kind, g.status
ORDER BY g.gateway_kind, g.status;

SELECT
    status,
    COUNT(*) AS change_count
FROM network_changes
GROUP BY status
ORDER BY status;

SELECT
    o.username,
    o.role_name,
    COUNT(a.approval_id) AS decisions
FROM network_operators o
LEFT JOIN change_approvals a
    ON a.reviewer_id = o.operator_id
GROUP BY o.operator_id, o.username, o.role_name
ORDER BY decisions DESC;

-- ============================================================
-- CTE: NETWORK CAPACITY AND ADDRESS UTILIZATION
-- ============================================================

WITH subnet_capacity AS (
    SELECT
        s.subnet_id,
        s.subnet_name,
        s.cidr,
        masklen(s.cidr) AS prefix_length,
        COUNT(i.instance_id) AS allocated_instances,
        power(
            2::NUMERIC,
            32 - masklen(s.cidr)
        ) AS total_addresses
    FROM subnets s
    LEFT JOIN network_instances i
        ON i.subnet_id = s.subnet_id
    GROUP BY
        s.subnet_id,
        s.subnet_name,
        s.cidr
)
SELECT
    subnet_name,
    cidr,
    total_addresses,
    allocated_instances,
    GREATEST(
        0,
        total_addresses - 5 - allocated_instances
    ) AS approximate_available_addresses
FROM subnet_capacity
ORDER BY subnet_name;

-- ============================================================
-- VALIDATION QUERIES
-- ============================================================

-- Routes pointing to unavailable or missing gateways.
SELECT
    r.route_id,
    r.destination,
    r.target_kind,
    g.gateway_name,
    g.status
FROM routes r
LEFT JOIN gateways g ON g.gateway_id = r.gateway_id
WHERE r.target_kind <> 'LOCAL'
  AND (
      g.gateway_id IS NULL
      OR g.status <> 'AVAILABLE'
  );

-- NAT gateways that are not in public subnets.
SELECT
    g.gateway_name,
    s.subnet_name,
    s.subnet_kind
FROM gateways g
LEFT JOIN subnets s ON s.subnet_id = g.subnet_id
WHERE g.gateway_kind = 'NAT'
  AND (
      s.subnet_id IS NULL
      OR s.subnet_kind <> 'PUBLIC'
  );

-- Subnet and VPC containment.
SELECT
    v.vpc_name,
    s.subnet_name,
    s.cidr AS subnet_cidr,
    v.cidr AS vpc_cidr
FROM subnets s
JOIN vpcs v ON v.vpc_id = s.vpc_id
WHERE NOT (s.cidr <<= v.cidr);

-- Unresolved change requests.
SELECT
    change_id,
    description,
    status,
    created_at
FROM network_changes
WHERE status = 'REQUESTED'
ORDER BY created_at;

-- ============================================================
-- AUDIT REPORT
-- ============================================================

SELECT
    audit_id,
    action,
    resource_type,
    resource_id,
    details,
    created_at
FROM network_audit
ORDER BY created_at DESC;

-- ============================================================
-- TRANSACTIONAL APPLICATION EXAMPLE
-- ============================================================

-- This transaction applies the independently approved sample
-- change using the authorized cloud operator.

BEGIN;

CALL apply_network_change(
    (
        SELECT change_id
        FROM network_changes
        WHERE description =
            'Add a redundant private application subnet'
        ORDER BY change_id DESC
        LIMIT 1
    ),
    (
        SELECT operator_id
        FROM network_operators
        WHERE username = 'cloud-operator'
    )
);

COMMIT;

-- ============================================================
-- FINAL STATE
-- ============================================================

SELECT
    change_id,
    description,
    status,
    updated_at
FROM network_changes
ORDER BY change_id;

SELECT
    vpc_name,
    subnet_name,
    subnet_cidr,
    subnet_kind,
    route_table
FROM v_network_inventory
ORDER BY subnet_name;
