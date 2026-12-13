#!/usr/bin/env python3
"""Bounded queue backpressure simulator.

Controls overloaded systems by limiting queue capacity, accepting only
available work, processing within service capacity, and rejecting excess work.
"""

import argparse
import sys
from dataclasses import dataclass


@dataclass
class Metrics:
    accepted: int = 0
    processed: int = 0
    rejected: int = 0
    peak_queue: int = 0
    remaining: int = 0


class BackpressureController:
    def __init__(self, capacity: int, service_rate: int):
        if capacity <= 0:
            raise ValueError("Queue capacity must be positive.")
        if service_rate < 0:
            raise ValueError("Service rate cannot be negative.")

        self.capacity = capacity
        self.service_rate = service_rate
        self.queue = 0
        self.metrics = Metrics()

    def submit(self, incoming: int) -> tuple[int, int]:
        if incoming < 0:
            raise ValueError("Incoming workload cannot be negative.")

        available = self.capacity - self.queue
        accepted = min(incoming, available)
        rejected = incoming - accepted

        self.queue += accepted

        self.metrics.accepted += accepted
        self.metrics.rejected += rejected
        self.metrics.peak_queue = max(
            self.metrics.peak_queue, self.queue
        )

        return accepted, rejected

    def process(self) -> int:
        processed = min(self.queue, self.service_rate)
        self.queue -= processed
        self.metrics.processed += processed
        return processed

    def simulate(self, arrivals: int, ticks: int) -> Metrics:
        if arrivals < 0:
            raise ValueError("Arrival rate cannot be negative.")
        if ticks <= 0:
            raise ValueError("Ticks must be positive.")

        for tick in range(1, ticks + 1):
            accepted, rejected = self.submit(arrivals)
            processed = self.process()

            print(
                f"Tick {tick:3d} | "
                f"Incoming: {arrivals:5d} | "
                f"Accepted: {accepted:5d} | "
                f"Processed: {processed:5d} | "
                f"Rejected: {rejected:5d} | "
                f"Queue: {self.queue:5d}"
            )

        self.metrics.remaining = self.queue
        return self.metrics


def main():
    parser = argparse.ArgumentParser(
        description="Simulate bounded queue backpressure."
    )

    parser.add_argument("--arrivals", type=int, default=15)
    parser.add_argument("--service", type=int, default=10)
    parser.add_argument("--capacity", type=int, default=20)
    parser.add_argument("--ticks", type=int, default=10)

    args = parser.parse_args()

    if args.arrivals < 0:
        parser.error("--arrivals cannot be negative.")
    if args.service < 0:
        parser.error("--service cannot be negative.")
    if args.capacity <= 0:
        parser.error("--capacity must be positive.")
    if args.ticks <= 0:
        parser.error("--ticks must be positive.")

    controller = BackpressureController(
        capacity=args.capacity,
        service_rate=args.service
    )

    print("\nBACKPRESSURE SIMULATION")
    print("=" * 105)

    metrics = controller.simulate(
        arrivals=args.arrivals,
        ticks=args.ticks
    )

    print("\nFINAL RESULTS")
    print("=" * 40)
    print(f"Total accepted : {metrics.accepted}")
    print(f"Total processed: {metrics.processed}")
    print(f"Total rejected : {metrics.rejected}")
    print(f"Peak queue     : {metrics.peak_queue}")
    print(f"Remaining work : {metrics.remaining}")

    total = metrics.accepted + metrics.rejected
    rejection_rate = (
        metrics.rejected / total * 100 if total else 0.0
    )

    print(f"Rejection rate : {rejection_rate:.2f}%")

    if metrics.rejected:
        print("Status         : OVERLOADED")
    elif metrics.remaining:
        print("Status         : QUEUE PENDING")
    else:
        print("Status         : STABLE")

    print("=" * 40)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OverflowError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        sys.exit(1)
