#!/usr/bin/env python3
"""
Distributed Tracing: Trace IDs, Spans, Context Propagation, and Request Tracing.

A self-contained distributed tracing simulator using Python standard library.
Demonstrates W3C Trace Context propagation, nested spans, sampling,
exception recording, latency measurement, trace export, and JSON persistence.
"""

from __future__ import annotations

import json
import random
import re
import threading
import time
import uuid

from contextlib import contextmanager
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any, Iterator


TRACEPARENT_PATTERN = re.compile(
    r"^00-([0-9a-f]{32})-([0-9a-f]{16})-([0-9a-f]{2})$"
)


class SpanStatus(str, Enum):
    UNSET = "UNSET"
    OK = "OK"
    ERROR = "ERROR"


@dataclass
class SpanContext:
    trace_id: str
    span_id: str
    trace_flags: int = 1
    remote: bool = False

    def __post_init__(self) -> None:
        if not re.fullmatch(r"[0-9a-f]{32}", self.trace_id):
            raise ValueError("Trace ID must contain 32 lowercase hex characters")
        if self.trace_id == "0" * 32:
            raise ValueError("Zero trace ID is invalid")
        if not re.fullmatch(r"[0-9a-f]{16}", self.span_id):
            raise ValueError("Span ID must contain 16 lowercase hex characters")
        if self.span_id == "0" * 16:
            raise ValueError("Zero span ID is invalid")
        if not 0 <= self.trace_flags <= 255:
            raise ValueError("Invalid trace flags")

    def to_traceparent(self) -> str:
        return (
            f"00-{self.trace_id}-{self.span_id}-"
            f"{self.trace_flags:02x}"
        )

    @classmethod
    def from_traceparent(cls, header: str) -> SpanContext:
        match = TRACEPARENT_PATTERN.fullmatch(header.strip().lower())

        if not match:
            raise ValueError("Invalid W3C traceparent header")

        trace_id, span_id, flags = match.groups()

        return cls(
            trace_id=trace_id,
            span_id=span_id,
            trace_flags=int(flags, 16),
            remote=True,
        )


@dataclass
class Span:
    name: str
    context: SpanContext
    parent_span_id: str | None
    start_ns: int = field(default_factory=time.time_ns)
    end_ns: int | None = None
    status: SpanStatus = SpanStatus.UNSET
    attributes: dict[str, Any] = field(default_factory=dict)
    events: list[dict[str, Any]] = field(default_factory=list)
    exception: str | None = None

    @property
    def duration_ms(self) -> float | None:
        if self.end_ns is None:
            return None
        return (self.end_ns - self.start_ns) / 1_000_000

    def set_attribute(self, key: str, value: Any) -> None:
        if not key or len(key) > 128:
            raise ValueError("Invalid attribute name")
        if not isinstance(value, (str, int, float, bool)):
            raise TypeError("Span attributes must be scalar values")
        if isinstance(value, float) and not (value == value and abs(value) != float("inf")):
            raise ValueError("Non-finite attribute values are not allowed")
        self.attributes[key] = value

    def add_event(self, name: str, **attributes: Any) -> None:
        self.events.append({
            "name": name,
            "timestamp_ns": time.time_ns(),
            "attributes": attributes,
        })

    def record_exception(self, exc: Exception) -> None:
        self.exception = type(exc).__name__
        self.status = SpanStatus.ERROR
        self.add_event(
            "exception",
            exception_type=type(exc).__name__,
            message=str(exc)[:512],
        )

    def finish(self) -> None:
        if self.end_ns is not None:
            raise RuntimeError("Span has already ended")
        self.end_ns = time.time_ns()


class Sampler:
    def __init__(self, probability: float = 1.0):
        if not 0.0 <= probability <= 1.0:
            raise ValueError("Sampling probability must be between 0 and 1")
        self.probability = probability

    def should_sample(self) -> bool:
        return random.random() < self.probability


class TraceExporter:
    def __init__(self, output_file: str = "traces.json"):
        self.output_file = Path(output_file)
        self._spans: list[Span] = []
        self._lock = threading.Lock()

    def export(self, span: Span) -> None:
        with self._lock:
            self._spans.append(span)

    def get_spans(self) -> list[Span]:
        with self._lock:
            return list(self._spans)

    def save(self) -> None:
        with self._lock:
            records = [
                {
                    "trace_id": span.context.trace_id,
                    "span_id": span.context.span_id,
                    "parent_span_id": span.parent_span_id,
                    "name": span.name,
                    "start_ns": span.start_ns,
                    "end_ns": span.end_ns,
                    "duration_ms": span.duration_ms,
                    "status": span.status.value,
                    "attributes": span.attributes,
                    "events": span.events,
                    "exception": span.exception,
                }
                for span in self._spans
            ]

        temporary = self.output_file.with_suffix(
            self.output_file.suffix + ".tmp"
        )
        temporary.write_text(
            json.dumps(records, indent=2),
            encoding="utf-8",
        )
        temporary.replace(self.output_file)


class Tracer:
    def __init__(
        self,
        service_name: str,
        exporter: TraceExporter,
        sampler: Sampler | None = None,
    ):
        self.service_name = service_name
        self.exporter = exporter
        self.sampler = sampler or Sampler()
        self._local = threading.local()

    def _stack(self) -> list[Span]:
        if not hasattr(self._local, "stack"):
            self._local.stack = []
        return self._local.stack

    def extract(self, traceparent: str) -> SpanContext:
        return SpanContext.from_traceparent(traceparent)

    def inject(self, span: Span) -> dict[str, str]:
        return {"traceparent": span.context.to_traceparent()}

    @contextmanager
    def start_span(
        self,
        name: str,
        parent_context: SpanContext | None = None,
        attributes: dict[str, Any] | None = None,
    ) -> Iterator[Span | None]:

        stack = self._stack()
        parent = stack[-1] if stack else None

        if parent_context is not None:
            if parent is not None:
                raise RuntimeError(
                    "Cannot specify external context inside an active span"
                )
            trace_id = parent_context.trace_id
            parent_span_id = parent_context.span_id
            flags = parent_context.trace_flags
            sampled = bool(flags & 1)
        elif parent is not None:
            trace_id = parent.context.trace_id
            parent_span_id = parent.context.span_id
            flags = parent.context.trace_flags
            sampled = bool(flags & 1)
        else:
            trace_id = uuid.uuid4().hex
            parent_span_id = None
            sampled = self.sampler.should_sample()
            flags = 1 if sampled else 0

        if not sampled:
            yield None
            return

        span = Span(
            name=name,
            context=SpanContext(trace_id, uuid.uuid4().hex[:16], flags),
            parent_span_id=parent_span_id,
        )

        span.set_attribute("service.name", self.service_name)

        for key, value in (attributes or {}).items():
            span.set_attribute(key, value)

        stack.append(span)

        try:
            yield span
            if span.status == SpanStatus.UNSET:
                span.status = SpanStatus.OK
        except Exception as exc:
            span.record_exception(exc)
            raise
        finally:
            span.finish()
            if not stack or stack[-1] is not span:
                raise RuntimeError("Span stack corruption detected")
            stack.pop()
            self.exporter.export(span)


class OrderService:
    def __init__(self, tracer: Tracer):
        self.tracer = tracer

    def process_payment(self, order_id: str) -> str:
        with self.tracer.start_span(
            "payment.process",
            attributes={"order.id": order_id},
        ) as span:
            if span:
                span.add_event("payment.validation.started")

            time.sleep(0.015)

            if span:
                span.add_event("payment.authorized")

            return "PAYMENT_AUTHORIZED"

    def create_order(self, order_id: str) -> str:
        with self.tracer.start_span(
            "order.create",
            attributes={
                "order.id": order_id,
                "http.request.method": "POST",
            },
        ) as span:

            if span:
                span.add_event("order.validation.completed")

                headers = self.tracer.inject(span)
                remote_context = self.tracer.extract(
                    headers["traceparent"]
                )
            else:
                remote_context = None

            with self.tracer.start_span(
                "inventory.reserve",
                parent_context=remote_context,
            ) as inventory_span:

                if inventory_span:
                    inventory_span.set_attribute(
                        "inventory.operation", "reserve"
                    )

                time.sleep(0.010)

            return self.process_payment(order_id)


def main() -> None:
    exporter = TraceExporter()
    tracer = Tracer(
        service_name="order-service",
        exporter=exporter,
        sampler=Sampler(1.0),
    )

    service = OrderService(tracer)

    print("Distributed tracing demonstration")

    try:
        result = service.create_order("ORD-1001")
        print("Order result:", result)

    except Exception as exc:
        print("Request failed:", exc)

    print("\nExported spans:")

    for span in exporter.get_spans():
        print(
            f"{span.name:20} "
            f"trace={span.context.trace_id} "
            f"span={span.context.span_id} "
            f"parent={span.parent_span_id} "
            f"duration={span.duration_ms:.3f}ms "
            f"status={span.status.value}"
        )

    exporter.save()
    print("\nTrace data saved to traces.json")

    # Validate context propagation and hierarchy.
    spans = exporter.get_spans()
    assert len(spans) == 3
    assert len({s.context.trace_id for s in spans}) == 1

    payment = next(s for s in spans if s.name == "payment.process")
    inventory = next(s for s in spans if s.name == "inventory.reserve")
    order = next(s for s in spans if s.name == "order.create")

    assert payment.parent_span_id == order.context.span_id
    assert inventory.parent_span_id == order.context.span_id
    assert all(s.end_ns is not None for s in spans)

    print("All tracing assertions passed.")


if __name__ == "__main__":
    main()
