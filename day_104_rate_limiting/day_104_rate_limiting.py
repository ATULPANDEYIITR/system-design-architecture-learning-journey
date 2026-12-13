#!/usr/bin/env python3
"""
Rate Limiting Simulator
Algorithms: Token Bucket, Leaky Bucket, Sliding Window.

Usage:
    python rate_limiter.py token 10 5 2
    python rate_limiter.py leaky 10 5 2
    python rate_limiter.py sliding 10 5 2

Arguments:
    algorithm       token, leaky, or sliding
    capacity        Maximum requests or bucket capacity
    window_ms       Sliding window duration in milliseconds
    refill_rate    Refill/leak rate in requests per second

Input:
    One non-negative timestamp in milliseconds per line.
"""

import argparse
import sys
from collections import deque
from decimal import Decimal, InvalidOperation


class RateLimiter:
    def __init__(self, algorithm, capacity, window_ms, rate):
        if algorithm not in {"token", "leaky", "sliding"}:
            raise ValueError("Unsupported algorithm.")

        if capacity <= 0 or window_ms <= 0 or rate <= 0:
            raise ValueError("Capacity, window, and rate must be positive.")

        self.algorithm = algorithm
        self.capacity = capacity
        self.window_ms = window_ms
        self.rate = Decimal(str(rate))

        self.tokens = Decimal(capacity)
        self.water = Decimal(0)
        self.last_timestamp = None
        self.requests = deque()

    def allow(self, timestamp):
        if timestamp < 0:
            raise ValueError("Timestamp cannot be negative.")

        if self.last_timestamp is not None:
            if timestamp < self.last_timestamp:
                raise ValueError("Timestamps must be non-decreasing.")

        if self.algorithm == "token":
            return self._token_bucket(timestamp)

        if self.algorithm == "leaky":
            return self._leaky_bucket(timestamp)

        return self._sliding_window(timestamp)

    def _token_bucket(self, timestamp):
        if self.last_timestamp is not None:
            elapsed = timestamp - self.last_timestamp
            refill = self.rate * Decimal(elapsed) / Decimal(1000)

            self.tokens = min(
                Decimal(self.capacity),
                self.tokens + refill
            )

        self.last_timestamp = timestamp

        if self.tokens >= 1:
            self.tokens -= 1
            return True

        return False

    def _leaky_bucket(self, timestamp):
        if self.last_timestamp is not None:
            elapsed = timestamp - self.last_timestamp
            leaked = self.rate * Decimal(elapsed) / Decimal(1000)

            self.water = max(
                Decimal(0),
                self.water - leaked
            )

        self.last_timestamp = timestamp

        if self.water + 1 <= self.capacity:
            self.water += 1
            return True

        return False

    def _sliding_window(self, timestamp):
        cutoff = timestamp - self.window_ms

        while self.requests and self.requests[0] <= cutoff:
            self.requests.popleft()

        if len(self.requests) >= self.capacity:
            return False

        self.requests.append(timestamp)
        return True


def parse_arguments():
    parser = argparse.ArgumentParser(
        description="Rate limiting algorithm simulator."
    )

    parser.add_argument(
        "algorithm",
        choices=["token", "leaky", "sliding"]
    )

    parser.add_argument("capacity", type=int)
    parser.add_argument("window_ms", type=int)
    parser.add_argument("rate", type=Decimal)

    args = parser.parse_args()

    if args.capacity <= 0:
        parser.error("capacity must be positive")

    if args.window_ms <= 0:
        parser.error("window_ms must be positive")

    if not args.rate.is_finite() or args.rate <= 0:
        parser.error("rate must be a finite positive number")

    return args


def main():
    args = parse_arguments()

    limiter = RateLimiter(
        args.algorithm,
        args.capacity,
        args.window_ms,
        args.rate
    )

    print("Timestamp(ms),Decision")

    try:
        for line_number, line in enumerate(sys.stdin, start=1):
            value = line.strip()

            if not value:
                continue

            try:
                timestamp = int(value)
            except ValueError:
                raise ValueError(
                    f"Invalid timestamp on line {line_number}."
                )

            decision = limiter.allow(timestamp)

            print(
                f"{timestamp},"
                f"{'ALLOW' if decision else 'DENY'}"
            )

    except (ValueError, InvalidOperation) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
