"""Day 111 - delivery semantics and an idempotent event consumer."""
from dataclasses import dataclass

@dataclass(frozen=True)
class Event:
    event_id: str
    event_type: str
    amount: int

EVENTS = [
    Event("evt-1001","order-paid",500), Event("evt-1002","order-paid",750),
    Event("evt-1001","order-paid",500), Event("evt-1003","refund-issued",250),
    Event("evt-1002","order-paid",750)
]

def process_at_least_once(events):
    # Demonstrates why redelivery may repeat a non-idempotent side effect.
    return sum(event.amount for event in events), len(events)

def process_idempotently(events):
    processed_ids = set()
    ledger_total = 0
    applied = 0
    for event in events:
        if event.event_id in processed_ids:
            print("duplicate ignored:", event.event_id)
            continue
        processed_ids.add(event.event_id)
        ledger_total += event.amount
        applied += 1
    return ledger_total, applied

def main():
    naive_total, naive_count = process_at_least_once(EVENTS)
    safe_total, safe_count = process_idempotently(EVENTS)
    print(f"At-least-once deliveries: {naive_count}, repeated effects possible, total={naive_total}")
    print(f"Idempotent effects: {safe_count}, unique events only, total={safe_total}")
    print("Production rule: persist dedupe key and business mutation in one transaction.")

if __name__ == "__main__":
    main()
