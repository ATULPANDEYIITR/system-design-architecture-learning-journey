-- Day 109: Consensus quorum exercise (PostgreSQL)
CREATE TABLE IF NOT EXISTS consensus_nodes (
    node_id TEXT PRIMARY KEY,
    available BOOLEAN NOT NULL,
    acknowledged BOOLEAN NOT NULL
);
INSERT INTO consensus_nodes VALUES
('n1',TRUE,TRUE),('n2',TRUE,TRUE),('n3',TRUE,TRUE),
('n4',FALSE,FALSE),('n5',FALSE,FALSE)
ON CONFLICT (node_id) DO UPDATE SET available=EXCLUDED.available,
 acknowledged=EXCLUDED.acknowledged;

-- Quorum = floor(N / 2) + 1. A proposal needs a majority of configured members.
WITH membership AS (
  SELECT COUNT(*) AS total_nodes,
         COUNT(*) FILTER (WHERE available AND acknowledged) AS votes
  FROM consensus_nodes
)
SELECT total_nodes, votes, (total_nodes / 2) + 1 AS required_quorum,
       CASE WHEN votes >= (total_nodes / 2) + 1 THEN 'COMMIT' ELSE 'NO_QUORUM' END AS decision
FROM membership;

-- A minority partition must not commit. Try changing availability for the exercise.
