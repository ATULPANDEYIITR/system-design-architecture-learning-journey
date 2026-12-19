"use strict";
// Day 116 - LLM Application Architecture: tenant-aware cache and bounded fallback.
const cache = new Map();
const TOKEN_BUDGET = 4000;
function keyFor(request) {
  return request.tenant + "|" + request.prompt.trim().toLowerCase();
}
function callModel(model, prompt) {
  if (model === "primary") throw new Error("primary provider timeout");
  return model + " response to: " + prompt.slice(0,40);
}
function handle(request) {
  if (!request.prompt.trim()) return {status:"REJECTED",reason:"empty prompt"};
  if (request.estimatedTokens > TOKEN_BUDGET) return {status:"REJECTED",reason:"token budget exceeded"};
  const key=keyFor(request);
  if (cache.has(key)) return {status:"CACHE_HIT",model:"cache",answer:cache.get(key)};
  const errors=[];
  for (const model of ["primary","fallback"]) {
    try {
      const answer=callModel(model,request.prompt);
      cache.set(key,answer);
      return {status:"OK",model,answer,attempts:errors.length+1};
    } catch (error) { errors.push(error.message); }
  }
  return {status:"UNAVAILABLE",errors};
}
const requests=[
 {tenant:"tenant-A",prompt:"Explain idempotency",estimatedTokens:900},
 {tenant:"tenant-A",prompt:"Explain idempotency",estimatedTokens:900},
 {tenant:"tenant-B",prompt:"Explain idempotency",estimatedTokens:900},
 {tenant:"tenant-A",prompt:"long prompt",estimatedTokens:9000}
];
for(const request of requests) console.log(handle(request));
console.log("Production must validate output, tool permissions, tenant quotas and cache freshness.");
