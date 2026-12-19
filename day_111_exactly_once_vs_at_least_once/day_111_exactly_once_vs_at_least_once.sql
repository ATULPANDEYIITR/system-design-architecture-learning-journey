-- Day 111: Exactly-once vs at-least-once (PostgreSQL idempotent inbox)
CREATE TABLE IF NOT EXISTS consumer_inbox (
  event_id TEXT PRIMARY KEY,
  event_type TEXT NOT NULL,
  amount_cents BIGINT NOT NULL CHECK (amount_cents >= 0),
  processed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TABLE IF NOT EXISTS account_ledger (
  ledger_id BIGSERIAL PRIMARY KEY,
  event_id TEXT NOT NULL UNIQUE REFERENCES consumer_inbox(event_id),
  amount_cents BIGINT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Repeated delivery uses the same stable event_id. ON CONFLICT prevents a second effect.
BEGIN;
WITH accepted AS (
  INSERT INTO consumer_inbox(event_id,event_type,amount_cents)
  VALUES ('evt-1001','order-paid',500)
  ON CONFLICT (event_id) DO NOTHING
  RETURNING event_id,amount_cents
)
INSERT INTO account_ledger(event_id,amount_cents)
SELECT event_id,amount_cents FROM accepted
ON CONFLICT (event_id) DO NOTHING;
COMMIT;

-- Repeat the block with evt-1001: the inbox insert returns no row, so no second ledger effect.
SELECT (SELECT COUNT(*) FROM consumer_inbox) AS unique_events,
       (SELECT COUNT(*) FROM account_ledger) AS business_effects,
       COALESCE((SELECT SUM(amount_cents) FROM account_ledger),0) AS ledger_total_cents;
