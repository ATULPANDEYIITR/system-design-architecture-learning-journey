"use strict";
// Day 120 - Global-Scale Platform: capacity model and stable tenant-to-shard mapping.
const crypto=require("node:crypto");
function estimate(dau,requestsPerUserDay,peakFactor,eventKb,retentionDays,replicas){
 const avg=dau*requestsPerUserDay/86400,peak=avg*peakFactor;
 const bytes=dau*requestsPerUserDay*eventKb*1024*retentionDays*replicas;
 return {averageQps:avg,peakQps:peak,retainedStorageGb:bytes/(1024**3)};
}
function shardForTenant(tenantId,shardCount){
 if(!Number.isInteger(shardCount)||shardCount<=0)throw new Error("invalid shard count");
 const digest=crypto.createHash("sha256").update(tenantId).digest();
 return Number(digest.readBigUInt64BE(0)%BigInt(shardCount));
}
console.log("Capacity estimate:",estimate(10_000_000,30,4,1.5,30,3));
for(const tenant of ["tenant-A","tenant-B","tenant-C"])console.log(tenant,"-> shard",shardForTenant(tenant,64));
console.log("Production needs shard movement, hot-tenant isolation and region failover.");
