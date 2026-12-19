"use strict";
// Day 111 - delivery semantics and idempotent consumer.
const events = [
  {id:"evt-1001",type:"order-paid",amount:500},
  {id:"evt-1002",type:"order-paid",amount:750},
  {id:"evt-1001",type:"order-paid",amount:500},
  {id:"evt-1003",type:"refund-issued",amount:250},
  {id:"evt-1002",type:"order-paid",amount:750}
];
function processAtLeastOnce(items) {
  return {deliveries:items.length,effects:items.length,total:items.reduce((s,e)=>s+e.amount,0)};
}
function processIdempotently(items) {
  const seen=new Set(); let total=0, applied=0;
  for(const event of items) {
    if(seen.has(event.id)){console.log("duplicate ignored:",event.id);continue;}
    seen.add(event.id); total+=event.amount; applied++;
  }
  return {uniqueEffects:applied,total};
}
console.log("At-least-once:",processAtLeastOnce(events));
console.log("Idempotent consumer:",processIdempotently(events));
console.log("Persist the dedupe key and business mutation atomically in production.");
