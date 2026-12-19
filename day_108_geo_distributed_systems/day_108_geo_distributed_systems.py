"""Day 108 - Geo-Distributed Systems: residency-aware regional routing."""
from dataclasses import dataclass
from typing import Iterable

@dataclass(frozen=True)
class Region:
    name: str
    residency: str
    healthy: bool
    p95_ms: int
    replication_lag_s: int

REGIONS = [
    Region("ap-south", "IN", True, 42, 12),
    Region("ap-southeast", "SG", True, 68, 3),
    Region("eu-west", "EU", True, 95, 2),
    Region("us-east", "US", False, 28, 0),
]

def choose_region(regions: Iterable[Region], residency: str, max_lag_s: int = 30):
    """Select the lowest-latency healthy region inside the required data boundary."""
    eligible = [r for r in regions if r.healthy and r.residency == residency
                and r.replication_lag_s <= max_lag_s]
    return min(eligible, key=lambda r: r.p95_ms) if eligible else None

def main():
    for domain in ("IN", "EU", "US"):
        selected = choose_region(REGIONS, domain)
        if selected:
            print(f"{domain}: route to {selected.name} ({selected.p95_ms} ms p95)")
        else:
            print(f"{domain}: no eligible healthy region; fail safely and escalate")
    print("Routing never relaxes residency policy to improve latency.")

if __name__ == "__main__":
    main()
