-- Day 108: Geo-Distributed Systems (PostgreSQL)
CREATE TABLE IF NOT EXISTS regions (
    region_id TEXT PRIMARY KEY,
    residency_domain TEXT NOT NULL,
    healthy BOOLEAN NOT NULL,
    p95_latency_ms INTEGER NOT NULL CHECK (p95_latency_ms >= 0),
    replication_lag_seconds INTEGER NOT NULL CHECK (replication_lag_seconds >= 0),
    observed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
INSERT INTO regions VALUES
('ap-south','IN',TRUE,42,12,NOW()),
('ap-southeast','SG',TRUE,68,3,NOW()),
('eu-west','EU',TRUE,95,2,NOW()),
('us-east','US',FALSE,28,0,NOW())
ON CONFLICT (region_id) DO UPDATE SET healthy=EXCLUDED.healthy,
 p95_latency_ms=EXCLUDED.p95_latency_ms,
 replication_lag_seconds=EXCLUDED.replication_lag_seconds,
 observed_at=EXCLUDED.observed_at;

-- Residency and replication lag are mandatory filters. Latency is optimized afterward.
PREPARE choose_region(TEXT, INTEGER) AS
SELECT region_id, p95_latency_ms, replication_lag_seconds
FROM regions
WHERE residency_domain = $1 AND healthy = TRUE AND replication_lag_seconds <= $2
ORDER BY p95_latency_ms ASC
LIMIT 1;
EXECUTE choose_region('IN', 30);
EXECUTE choose_region('US', 30); -- no eligible row: do not bypass policy

-- Operational view: unhealthy or lagging regions require investigation.
SELECT region_id, residency_domain, p95_latency_ms, replication_lag_seconds
FROM regions
WHERE healthy = FALSE OR replication_lag_seconds > 30
ORDER BY replication_lag_seconds DESC;
