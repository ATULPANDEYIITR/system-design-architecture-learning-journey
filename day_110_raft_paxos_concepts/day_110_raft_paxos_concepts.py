"""Day 110 - Raft & Paxos concepts: a teaching simulation of quorum rounds."""
from dataclasses import dataclass

@dataclass
class Acceptor:
    node_id: str
    promised_ballot: int = -1
    accepted_ballot: int = -1
    accepted_value: str | None = None

    def prepare(self, ballot: int):
        if ballot <= self.promised_ballot:
            return None
        self.promised_ballot = ballot
        return (self.accepted_ballot, self.accepted_value)

    def accept(self, ballot: int, value: str) -> bool:
        if ballot < self.promised_ballot:
            return False
        self.promised_ballot = ballot
        self.accepted_ballot, self.accepted_value = ballot, value
        return True

def paxos_round(acceptors, ballot, proposed_value):
    promises = [a.prepare(ballot) for a in acceptors]
    quorum = len(acceptors) // 2 + 1
    valid = [p for p in promises if p is not None]
    if len(valid) < quorum:
        return "NO_PREPARE_QUORUM"
    prior = [(b, v) for b, v in valid if v is not None]
    # Preserve the value attached to the highest previously accepted ballot.
    value = max(prior, key=lambda pair: pair[0])[1] if prior else proposed_value
    accepted = sum(a.accept(ballot, value) for a in acceptors)
    return f"DECIDED {value}" if accepted >= quorum else "NO_ACCEPT_QUORUM"

def main():
    nodes = [Acceptor(f"a{i}") for i in range(1, 6)]
    print("Raft election: 3 votes out of 5 is a majority; candidate can become leader.")
    print("Paxos single-decree round:", paxos_round(nodes, 7, "config-v1"))
    print("Higher ballot round:", paxos_round(nodes, 8, "config-v2"))
    print("Teaching model: no network, disk persistence, retries or log replication.")

if __name__ == "__main__":
    main()
