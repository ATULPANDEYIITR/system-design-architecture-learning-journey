# Day 110: Raft & Paxos Concepts

**Level:** Expert  
**Module:** Distributed Systems  
**Roadmap focus:** Leader election, terms, voting, promises, ballots, accepted proposals and quorum intersection.

## 1. Problem statement

Compare two foundational approaches to consensus. Raft uses leader election and replicated logs with terms; Paxos uses proposal numbers, promises and accept quorums. Both rely on quorum intersection to preserve safety.

The objective is to convert an architecture concept into a small executable model. The code uses deterministic sample data and standard language features so that the core algorithm can be understood without requiring a distributed cluster or paid cloud account.

## 2. Learning objectives

1. Describe Raft terms, candidate voting, leader election and log replication at a conceptual level.
2. Explain Paxos prepare/promise and accept/accepted phases.
3. Implement a simplified majority election and a single-decree Paxos acceptor round.
4. Explain why proposal/term numbers must be monotonic and why a new proposer must respect previously accepted values.

## 3. Reference architecture

- Raft: follower → candidate → leader
- Raft: request vote → majority → append entries → majority commit
- Paxos: proposer sends Prepare(ballot)
- Acceptors promise not to accept lower ballots and return prior accepted proposal
- Proposer chooses the highest previously accepted value, sends Accept
- Majority acceptance decides the value

A production architecture separates the data plane (serving requests and moving data) from the control plane (configuration, policy, topology and deployment). Failure of either plane should be considered explicitly. Health signals need timestamps and freshness limits; a stale health check is not proof that a region, broker or model is currently safe to use.

## 4. Request or event flow

`Raft RequestVote(term, candidate) → votes; Paxos Prepare(ballot) → promises + accepted value; Accept(ballot, value) → accepted acknowledgements.`

Treat each stage as an observable boundary. Record a correlation identifier, decision reason, duration and outcome. Do not log credentials, customer payloads or other sensitive data merely to simplify debugging.

## 5. Key design decisions and trade-offs

1. Raft is designed for understandability and a practical replicated log; Paxos is a family of protocols with several variants.

2. A leader reduces coordination for steady-state writes but elections interrupt progress.

3. A promise must be durable before an acceptor responds in a real Paxos system.

4. This lab is deliberately a single-decree teaching model and omits retransmission, membership changes, snapshots and log repair.

## 6. Data model and sample exercise

The examples use a compact in-memory model. The SQL file creates a relational representation so that the same design can be queried, constrained and reviewed.

**Sample records**

- `a1 | 0`
- `a2 | 0`
- `a3 | 0`
- `a4 | 0`
- `a5 | 0`

Interpret the sample values before changing the code. Some fields represent hard constraints; others are performance objectives. Mixing those categories can lead to unsafe architecture decisions.

## 7. Implementations

| File | Implementation |
|---|---|
| `day_110_raft_paxos_concepts.py` | Python 3 implementation with validation and a readable algorithm. |
| `day_110_raft_paxos_concepts.js` | Node.js implementation using built-in language facilities. |
| `day_110_raft_paxos_concepts.cpp` | C++17 implementation using standard containers and explicit error handling. |
| `day_110_raft_paxos_concepts.java` | Java 17 implementation with typed data structures and reusable methods. |
| `day_110_raft_paxos_concepts.sql` | PostgreSQL schema, sample data, constraints and architecture-oriented queries. |
| `README.md` | Architecture explanation, execution guide, complexity and review questions. |

All four programs model the same core concept, but they are independent implementations. They do not open production network ports or modify infrastructure.

## 8. Execution instructions

Run commands from this directory:

```bash
python day_110_raft_paxos_concepts.py
node day_110_raft_paxos_concepts.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_raft_paxos_concepts.cpp -o day_demo
./day_demo
javac day_110_raft_paxos_concepts.java
java day_110_raft_paxos_concepts
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler such as GCC/Clang, Java 17+, and PostgreSQL 14+ for the database exercise.

Execute SQL in a disposable learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_110_raft_paxos_concepts.sql
```

The SQL is PostgreSQL-oriented. Review the script before running it in any shared database.

## 9. Complexity analysis

Both examples collect O(N) responses per round. Majority is floor(N/2)+1. Real Raft/Paxos implementations add persistence, retries, concurrency, log matching and membership transitions.

Complexity describes the educational algorithm, not the end-to-end production service. Network round trips, storage I/O, serialization, retries, contention and cache misses can dominate CPU complexity.

## 10. Hands-on extensions

1. Add at least three new records that exercise normal, boundary and failure conditions.
2. Add explicit validation for malformed input and document whether the system should reject, retry or quarantine it.
3. Write a unit test for the most important invariant in this day's design.
4. Add a failure-injection case, such as a node loss, stale replica, duplicate event, late message, model timeout or unavailable dependency.
5. Add an architecture diagram to your notes and label the trust boundaries, data stores, network calls and recovery path.
6. Compare the program output with the PostgreSQL query results and explain any difference.

## 11. Production-readiness checklist

- Define functional requirements, capacity assumptions, service boundaries and non-functional objectives before selecting tools.
- Identify the failure model: process crash, host loss, network partition, overload, stale data, operator error and dependency outage.
- Apply authentication, authorization, least privilege, encryption and secrets management at every trust boundary.
- Add timeouts, bounded retries with jitter, backpressure, idempotency and explicit overload behavior.
- Measure user-visible latency, error rate, saturation and recovery behavior; define SLI/SLO targets.
- Automate repeatable deployment and rollback, but require approval for destructive or irreversible changes.
- Test backup/restore and disaster recovery; verify the recovery process with measured evidence.
- Preserve audit events and decision reasons without collecting unnecessary sensitive payloads.

## 12. Completion criteria

- [ ] Explain the problem and reference architecture in your own words.
- [ ] Run the Python, JavaScript, C++17 and Java examples.
- [ ] Run the PostgreSQL script and understand its constraints and queries.
- [ ] Complete the six hands-on extensions or document why a particular extension is not applicable.
- [ ] State at least two design trade-offs and one failure mode that the demo does not fully model.

## 13. Review questions

1. Which requirement is a hard constraint, and which is an optimization objective?
2. What is the most important invariant the implementation must preserve?
3. What happens when a dependency is slow, unavailable or returns stale information?
4. How would the architecture change at 10 times and 100 times the current load?
5. Which evidence would you retain to investigate a production incident?

**Important:** The project is an educational reference implementation. Sample data is synthetic. Do not commit passwords, API keys, private certificates, personal data or production connection strings.
