"""Day 109 - Consensus: majority quorum and replicated-log commit simulation."""
from dataclasses import dataclass

@dataclass
class Node:
    node_id: str
    available: bool
    acknowledged: bool = False

def quorum_size(cluster_size: int) -> int:
    if cluster_size <= 0:
        raise ValueError("cluster size must be positive")
    return cluster_size // 2 + 1

def decide(nodes, proposal: str):
    """A simple crash-failure model: commit only when a majority acknowledges."""
    if not proposal:
        raise ValueError("proposal cannot be empty")
    votes = sum(1 for n in nodes if n.available and n.acknowledged)
    required = quorum_size(len(nodes))
    return {"proposal": proposal, "votes": votes, "required": required,
            "decision": "COMMIT" if votes >= required else "NO_QUORUM"}

def main():
    cluster = [Node("n1",True,True), Node("n2",True,True),
               Node("n3",True,True), Node("n4",False,False), Node("n5",False,False)]
    print("Five-node cluster quorum:", quorum_size(len(cluster)))
    print("Decision:", decide(cluster, "order-42"))
    cluster[2].acknowledged = False
    print("After one more node stops acknowledging:", decide(cluster, "order-43"))
    print("This is a teaching model, not a complete Raft or Paxos implementation.")

if __name__ == "__main__":
    main()
