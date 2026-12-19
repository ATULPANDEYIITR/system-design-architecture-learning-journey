"use strict";
// Day 109 - Consensus: majority quorum and replicated-log commit simulation.
function quorumSize(clusterSize) {
  if (!Number.isInteger(clusterSize) || clusterSize <= 0) throw new Error("invalid cluster size");
  return Math.floor(clusterSize / 2) + 1;
}
function decide(nodes, proposal) {
  if (!proposal) throw new Error("proposal cannot be empty");
  const votes = nodes.filter(n => n.available && n.acknowledged).length;
  const required = quorumSize(nodes.length);
  return {proposal, votes, required, decision: votes >= required ? "COMMIT" : "NO_QUORUM"};
}
const nodes = [
  {id:"n1",available:true,acknowledged:true},
  {id:"n2",available:true,acknowledged:true},
  {id:"n3",available:true,acknowledged:true},
  {id:"n4",available:false,acknowledged:false},
  {id:"n5",available:false,acknowledged:false}
];
console.log("Five-node cluster quorum:", quorumSize(nodes.length));
console.log("Decision:", decide(nodes, "order-42"));
nodes[2].acknowledged = false;
console.log("After one more node stops acknowledging:", decide(nodes, "order-43"));
console.log("Teaching model only; not a production consensus protocol.");
