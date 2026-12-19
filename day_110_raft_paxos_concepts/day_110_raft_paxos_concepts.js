"use strict";
// Day 110 - Raft & Paxos concepts: simplified single-decree Paxos acceptors.
class Acceptor {
  constructor(id) { this.id=id; this.promised=-1; this.acceptedBallot=-1; this.acceptedValue=null; }
  prepare(ballot) {
    if (ballot <= this.promised) return null;
    this.promised=ballot;
    return {ballot:this.acceptedBallot, value:this.acceptedValue};
  }
  accept(ballot,value) {
    if (ballot < this.promised) return false;
    this.promised=ballot; this.acceptedBallot=ballot; this.acceptedValue=value;
    return true;
  }
}
function paxosRound(nodes, ballot, proposed) {
  const promises=nodes.map(n=>n.prepare(ballot)).filter(Boolean);
  const quorum=Math.floor(nodes.length/2)+1;
  if(promises.length<quorum) return "NO_PREPARE_QUORUM";
  const prior=promises.filter(p=>p.value!==null).sort((a,b)=>b.ballot-a.ballot);
  const value=prior.length ? prior[0].value : proposed;
  const accepted=nodes.filter(n=>n.accept(ballot,value)).length;
  return accepted>=quorum ? "DECIDED "+value : "NO_ACCEPT_QUORUM";
}
const nodes=[1,2,3,4,5].map(id=>new Acceptor("a"+id));
console.log("Raft reminder: candidate needs majority votes in its term.");
console.log("Paxos round:",paxosRound(nodes,7,"config-v1"));
console.log("Next ballot:",paxosRound(nodes,8,"config-v2"));
console.log("Single-decree teaching model; not a production consensus library.");
