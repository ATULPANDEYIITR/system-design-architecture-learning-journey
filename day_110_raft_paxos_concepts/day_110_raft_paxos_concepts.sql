-- Day 110: Raft & Paxos concepts (single-decree Paxos state)
CREATE TABLE IF NOT EXISTS paxos_acceptors (
  acceptor_id TEXT PRIMARY KEY,
  promised_ballot BIGINT NOT NULL DEFAULT -1,
  accepted_ballot BIGINT,
  accepted_value TEXT
);
INSERT INTO paxos_acceptors(acceptor_id) VALUES ('a1'),('a2'),('a3'),('a4'),('a5')
ON CONFLICT DO NOTHING;

-- A prepare phase promises not to accept a lower ballot.
UPDATE paxos_acceptors SET promised_ballot = 7 WHERE promised_ballot < 7;
-- Inspect promises and previously accepted values before choosing a proposal.
SELECT acceptor_id, promised_ballot, accepted_ballot, accepted_value
FROM paxos_acceptors ORDER BY acceptor_id;

-- A candidate value can be accepted only when the ballot is not below the promise.
UPDATE paxos_acceptors
SET accepted_ballot = 7, accepted_value = 'config-v1'
WHERE promised_ballot <= 7;

-- Count acceptances; a five-member group needs 3. This is a teaching schema,
-- not a complete concurrent Paxos implementation or a durable protocol library.
SELECT COUNT(*) AS acceptances,
       (SELECT COUNT(*) / 2 + 1 FROM paxos_acceptors) AS quorum
FROM paxos_acceptors WHERE accepted_ballot = 7 AND accepted_value = 'config-v1';
