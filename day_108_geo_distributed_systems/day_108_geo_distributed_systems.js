"use strict";
// Day 108 - Geo-Distributed Systems: residency-aware regional routing.
const regions = [
  {name:"ap-south", residency:"IN", healthy:true, p95Ms:42, lagSeconds:12},
  {name:"ap-southeast", residency:"SG", healthy:true, p95Ms:68, lagSeconds:3},
  {name:"eu-west", residency:"EU", healthy:true, p95Ms:95, lagSeconds:2},
  {name:"us-east", residency:"US", healthy:false, p95Ms:28, lagSeconds:0}
];

function chooseRegion(candidates, residency, maxLagSeconds = 30) {
  // Filter first: an ineligible jurisdiction must never win on latency.
  const eligible = candidates.filter(r => r.healthy &&
    r.residency === residency && r.lagSeconds <= maxLagSeconds);
  eligible.sort((a, b) => a.p95Ms - b.p95Ms);
  return eligible[0] || null;
}

for (const domain of ["IN", "EU", "US"]) {
  const region = chooseRegion(regions, domain);
  console.log(region
    ? domain + ": route to " + region.name + " (" + region.p95Ms + " ms p95)"
    : domain + ": no eligible region; fail safely and escalate");
}
console.log("Latency is optimized only after residency and health constraints pass.");
