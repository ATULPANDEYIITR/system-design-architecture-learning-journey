CREATE TABLE IF NOT EXISTS global_capacity_assumptions(
 scenario_id TEXT PRIMARY KEY,daily_active_users BIGINT NOT NULL CHECK(daily_active_users>0),
 requests_per_user_day NUMERIC NOT NULL CHECK(requests_per_user_day>0),
 peak_factor NUMERIC NOT NULL CHECK(peak_factor>=1),event_size_kb NUMERIC NOT NULL CHECK(event_size_kb>0),
 retention_days INT NOT NULL CHECK(retention_days>0),replication_factor INT NOT NULL CHECK(replication_factor>0),
 logical_shards INT NOT NULL CHECK(logical_shards>0));
INSERT INTO global_capacity_assumptions VALUES('baseline',10000000,30,4,1.5,30,3,64)
ON CONFLICT(scenario_id) DO UPDATE SET daily_active_users=EXCLUDED.daily_active_users;
-- Convert product assumptions into average and peak request rates and replicated storage.
SELECT scenario_id,
 daily_active_users*requests_per_user_day/86400 AS average_qps,
 daily_active_users*requests_per_user_day/86400*peak_factor AS peak_qps,
 daily_active_users*requests_per_user_day*event_size_kb*1024*retention_days*replication_factor
   /POWER(1024,3) AS retained_storage_gb,
 logical_shards
FROM global_capacity_assumptions;
-- Production sizing also includes payload distribution, indexes, backups, cache, headroom,
-- compression, growth and replica lag. A tenant-shard directory supports controlled migration.
CREATE TABLE IF NOT EXISTS tenant_shard_directory(
 tenant_id TEXT PRIMARY KEY,logical_shard INT NOT NULL,home_region TEXT NOT NULL,
 routing_version INT NOT NULL DEFAULT 1,updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
