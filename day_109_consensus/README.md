# Day 109: Consensus

**Level:** Expert  
**Module:** Distributed Systems  
**Roadmap focus:** Agreement across distributed nodes, leader and quorum concepts, replicated state machines, safety and liveness.

## 1. Problem statement

Several nodes must agree on a value even when some nodes are slow or unavailable. A decision must not be committed by a minority partition.

The objective is to convert an architecture concept into a small executable model. The code uses deterministic sample data and standard language features so that the core algorithm can be understood without requiring a distributed cluster or paid cloud account.

## 2. Learning objectives

1. Explain consensus as agreement on an ordered value or log entry despite failures.
2. Calculate a majority quorum and distinguish safety from liveness.
3. Simulate acknowledgements and commit only after quorum.
4. Understand why network partitions can prevent progress without violating safety.

## 3. Reference architecture

- Client proposal
- Leader or proposer
- Replicated log / acceptor state
- Quorum communication
- Commit index / decided value
- State-machine application

A production architecture separates the data plane (serving requests and moving data) from the control plane (configuration, policy, topology and deployment). Failure of either plane should be considered explicitly. Health signals need timestamps and freshness limits; a stale health check is not proof that a region, broker or model is currently safe to use.

## 4. Request or event flow

`propose(value) → replicate to peers → count acknowledgements → COMMIT only when acknowledgements >= floor(N/2)+1`

Treat each stage as an observable boundary. Record a correlation identifier, decision reason, duration and outcome. Do not log credentials, customer payloads or other sensitive data merely to simplify debugging.

## 5. Key design decisions and trade-offs

1. A larger quorum increases fault tolerance only when the cluster membership and failure model are correctly defined.

2. A majority of N nodes tolerates at most floor((N-1)/2) crash failures in a simple fixed-membership model.

3. Safety means nodes do not decide conflicting values; liveness means progress eventually occurs under stated timing and availability assumptions.

4. Consensus does not make arbitrary network partitions disappear and does not replace application-level transactions.

## 6. Data model and sample exercise

The examples use a compact in-memory model. The SQL file creates a relational representation so that the same design can be queried, constrained and reviewed.

**Sample records**

- `node-1 | true | true`
- `node-2 | true | true`
- `node-3 | true | true`
- `node-4 | false | false`
- `node-5 | false | false`

Interpret the sample values before changing the code. Some fields represent hard constraints; others are performance objectives. Mixing those categories can lead to unsafe architecture decisions.

## 7. Implementations

| File | Implementation |
|---|---|
| `day_109_consensus.py` | Python 3 implementation with validation and a readable algorithm. |
| `day_109_consensus.js` | Node.js implementation using built-in language facilities. |
| `day_109_consensus.cpp` | C++17 implementation using standard containers and explicit error handling. |
| `day_109_consensus.java` | Java 17 implementation with typed data structures and reusable methods. |
| `day_109_consensus.sql` | PostgreSQL schema, sample data, constraints and architecture-oriented queries. |
| `README.md` | Architecture explanation, execution guide, complexity and review questions. |

All four programs model the same core concept, but they are independent implementations. They do not open production network ports or modify infrastructure.

## 8. Execution instructions

Run commands from this directory:

```bash
python day_109_consensus.py
node day_109_consensus.js
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_consensus.cpp -o day_demo
./day_demo
javac day_109_consensus.java
java day_109_consensus
```

Requirements: Python 3.10+, Node.js 18+, a C++17 compiler such as GCC/Clang, Java 17+, and PostgreSQL 14+ for the database exercise.

Execute SQL in a disposable learning database:

```bash
createdb system_design_lab
psql -d system_design_lab -f day_109_consensus.sql
```

The SQL is PostgreSQL-oriented. Review the script before running it in any shared database.

## 9. Complexity analysis

For N nodes, a simple proposal requires O(N) messages per round and O(N) acknowledgement state. Quorum decision is O(N) to count votes; optimized consensus protocols pipeline entries and batch replication.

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
