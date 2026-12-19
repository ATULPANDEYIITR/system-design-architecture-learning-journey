"""Day 120 - Global-Scale Platform: capacity estimation and tenant shard assignment."""
import hashlib
SECONDS_PER_DAY = 86400

def estimate_capacity(dau, requests_per_user_day, peak_factor,
                      event_kb, retention_days, replication_factor):
    average_qps = dau * requests_per_user_day / SECONDS_PER_DAY
    peak_qps = average_qps * peak_factor
    daily_storage_bytes = dau * requests_per_user_day * event_kb * 1024
    retained_bytes = daily_storage_bytes * retention_days * replication_factor
    return {"average_qps":average_qps,"peak_qps":peak_qps,
            "retained_storage_gb":retained_bytes/(1024**3)}

def shard_for_tenant(tenant_id, shard_count):
    if shard_count <= 0:
        raise ValueError("shard count must be positive")
    digest = hashlib.sha256(tenant_id.encode()).digest()
    return int.from_bytes(digest[:8],"big") % shard_count

if __name__ == "__main__":
    estimate=estimate_capacity(10_000_000,30,4,1.5,30,3)
    print("Capacity estimate:",estimate)
    for tenant in ("tenant-A","tenant-B","tenant-C"):
        print(tenant,"-> logical shard",shard_for_tenant(tenant,64))
    print("Hash assignment is stable; production still needs shard movement and hot-tenant controls.")
