// Day 108 - Geo-Distributed Systems. Build: g++ -std=c++17 -O2 day_108_geo_distributed_systems.cpp -o demo
#include <algorithm>
#include <iostream>
#include <optional>
#include <string>
#include <vector>

struct Region { std::string name, residency; bool healthy; int p95Ms, lagSeconds; };

std::optional<Region> chooseRegion(const std::vector<Region>& regions,
                                   const std::string& residency, int maxLagSeconds) {
    std::optional<Region> best;
    for (const auto& r : regions) {
        // Residency is a hard constraint, not a weighted preference.
        if (!r.healthy || r.residency != residency || r.lagSeconds > maxLagSeconds) continue;
        if (!best || r.p95Ms < best->p95Ms) best = r;
    }
    return best;
}

int main() {
    const std::vector<Region> regions = {
        {"ap-south","IN",true,42,12}, {"ap-southeast","SG",true,68,3},
        {"eu-west","EU",true,95,2}, {"us-east","US",false,28,0}
    };
    for (const auto& domain : {"IN","EU","US"}) {
        auto selected = chooseRegion(regions, domain, 30);
        if (selected) std::cout << domain << ": route to " << selected->name
                                << " (" << selected->p95Ms << " ms p95)\n";
        else std::cout << domain << ": no eligible region; fail safely\n";
    }
    std::cout << "Policy constraints take precedence over latency optimization.\n";
}
