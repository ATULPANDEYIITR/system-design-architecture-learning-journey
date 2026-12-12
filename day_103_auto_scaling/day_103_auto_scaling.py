#!/usr/bin/env python3
"""
Horizontal Auto Scaling and Elasticity Simulator

Evaluates CPU utilization and queue depth to determine
whether application instances should scale out, scale in,
or remain unchanged.
"""

import argparse
import math
import sys
from dataclasses import dataclass


CPU_TARGET = 70.0
CPU_SCALE_OUT_THRESHOLD = 75.0
CPU_SCALE_IN_THRESHOLD = 30.0
QUEUE_TARGET_PER_INSTANCE = 20
QUEUE_SCALE_IN_PER_INSTANCE = 10


@dataclass(frozen=True)
class ScalingResult:
    current_replicas: int
    desired_replicas: int
    action: str
    reason: str
    estimated_cpu_capacity: float


class AutoScaler:
    def __init__(
        self,
        min_replicas: int,
        max_replicas: int,
        max_step: int
    ):
        if min_replicas < 1:
            raise ValueError("Minimum replicas must be at least 1.")

        if max_replicas < min_replicas:
            raise ValueError("Maximum replicas cannot be below minimum.")

        if max_step < 1:
            raise ValueError("Scaling step must be at least 1.")

        self.min_replicas = min_replicas
        self.max_replicas = max_replicas
        self.max_step = max_step

    def evaluate(
        self,
        current_replicas: int,
        cpu_percent: float,
        queue_depth: int,
        scale_in_cooldown_elapsed: bool
    ) -> ScalingResult:

        if not self.min_replicas <= current_replicas <= self.max_replicas:
            raise ValueError("Current replicas are outside configured limits.")

        if not math.isfinite(cpu_percent) or not 0 <= cpu_percent <= 100:
            raise ValueError("CPU utilization must be between 0 and 100.")

        if queue_depth < 0:
            raise ValueError("Queue depth cannot be negative.")

        # Estimate capacity required to satisfy both workload indicators.
        cpu_required = math.ceil(
            current_replicas * cpu_percent / CPU_TARGET
        )

        queue_required = math.ceil(
            queue_depth / QUEUE_TARGET_PER_INSTANCE
        )

        required = max(
            self.min_replicas,
            cpu_required,
            queue_required
        )

        required = min(required, self.max_replicas)

        # Scale out immediately when a scale-out condition is detected.
        scale_out = (
            cpu_percent >= CPU_SCALE_OUT_THRESHOLD
            or queue_depth > current_replicas * QUEUE_TARGET_PER_INSTANCE
        )

        scale_in = (
            cpu_percent <= CPU_SCALE_IN_THRESHOLD
            and queue_depth < current_replicas * QUEUE_SCALE_IN_PER_INSTANCE
        )

        if scale_out and current_replicas < self.max_replicas:
            target = min(
                required,
                current_replicas + self.max_step,
                self.max_replicas
            )

            if target > current_replicas:
                action = "SCALE_OUT"
                reason = "High CPU utilization or excessive queue depth."
            else:
                action = "HOLD"
                reason = "Scaling conditions detected but calculated demand is satisfied."

        elif scale_in and scale_in_cooldown_elapsed:
            target = max(
                required,
                current_replicas - self.max_step,
                self.min_replicas
            )

            if target < current_replicas:
                action = "SCALE_IN"
                reason = "Low CPU utilization and low queue depth."
            else:
                action = "HOLD"
                reason = "Minimum capacity or calculated demand reached."

        elif scale_in and not scale_in_cooldown_elapsed:
            target = current_replicas
            action = "HOLD"
            reason = "Scale-in cooldown period has not elapsed."

        else:
            target = current_replicas
            action = "HOLD"
            reason = "Workload remains within the scaling hysteresis range."

        estimated_capacity = (
            cpu_percent * current_replicas / target
            if target > 0 else 0.0
        )

        return ScalingResult(
            current_replicas=current_replicas,
            desired_replicas=target,
            action=action,
            reason=reason,
            estimated_cpu_capacity=round(estimated_capacity, 2)
        )


def main():
    parser = argparse.ArgumentParser(
        description="Horizontal auto scaling decision engine."
    )

    parser.add_argument("--current", type=int, required=True)
    parser.add_argument("--cpu", type=float, required=True)
    parser.add_argument("--queue", type=int, required=True)
    parser.add_argument("--min", dest="minimum", type=int, default=2)
    parser.add_argument("--max", dest="maximum", type=int, default=20)
    parser.add_argument("--step", type=int, default=3)
    parser.add_argument(
        "--cooldown-elapsed",
        action="store_true",
        help="Indicates that the scale-in cooldown has elapsed."
    )

    args = parser.parse_args()

    try:
        scaler = AutoScaler(
            args.minimum,
            args.maximum,
            args.step
        )

        result = scaler.evaluate(
            args.current,
            args.cpu,
            args.queue,
            args.cooldown_elapsed
        )

        print("\nHORIZONTAL AUTO SCALING REPORT")
        print("=" * 40)
        print(f"Current replicas : {result.current_replicas}")
        print(f"Desired replicas : {result.desired_replicas}")
        print(f"Scaling action   : {result.action}")
        print(f"Reason           : {result.reason}")
        print(f"Projected CPU    : {result.estimated_cpu_capacity}%")
        print("=" * 40)

    except (ValueError, OverflowError) as error:
        print(f"Input error: {error}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
