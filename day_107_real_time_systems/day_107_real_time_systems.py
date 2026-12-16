#!/usr/bin/env python3
"""
REAL-TIME EVENT STREAMING HUB
Demonstrates WebSocket-style messaging, Server-Sent Events (SSE),
event broadcasting, subscriber management, replay, and backpressure.

Python 3.10+
No external dependencies.
"""

from __future__ import annotations

import json
import logging
import time
import uuid
from collections import deque
from dataclasses import dataclass
from threading import RLock
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

MAX_PAYLOAD_BYTES = 64 * 1024
MAX_HISTORY = 1000
MAX_QUEUE_SIZE = 100


@dataclass(frozen=True)
class Event:
    event_id: int
    event_type: str
    data: dict[str, Any]
    timestamp: float

    def to_json(self) -> str:
        return json.dumps({
            "id": self.event_id,
            "type": self.event_type,
            "data": self.data,
            "timestamp": self.timestamp
        }, separators=(",", ":"))

    def to_sse(self) -> str:
        payload = json.dumps(self.data, separators=(",", ":"))
        return (
            f"id: {self.event_id}\n"
            f"event: {self.event_type}\n"
            f"data: {payload}\n\n"
        )


class Subscriber:
    """Maintains an independently bounded event queue."""

    def __init__(self, subscriber_id: str, protocol: str):
        self.subscriber_id = subscriber_id
        self.protocol = protocol
        self.queue: deque[Event] = deque(maxlen=MAX_QUEUE_SIZE)
        self.dropped_events = 0
        self.connected = True

    def receive(self, event: Event) -> None:
        if not self.connected:
            return

        if len(self.queue) == self.queue.maxlen:
            self.dropped_events += 1

        self.queue.append(event)

    def consume(self) -> Event | None:
        if self.queue:
            return self.queue.popleft()
        return None

    def close(self) -> None:
        self.connected = False
        self.queue.clear()


class EventStreamingHub:
    """Thread-safe in-memory event broker."""

    def __init__(self):
        self._lock = RLock()
        self._next_id = 1
        self._history: deque[Event] = deque(maxlen=MAX_HISTORY)
        self._subscribers: dict[str, Subscriber] = {}

    @staticmethod
    def validate_event(event_type: str, data: dict[str, Any]) -> None:
        if not isinstance(event_type, str):
            raise TypeError("Event type must be a string.")

        if not event_type or len(event_type) > 100:
            raise ValueError("Event type must contain 1-100 characters.")

        if not isinstance(data, dict):
            raise TypeError("Event data must be a dictionary.")

        try:
            encoded = json.dumps(
                data,
                allow_nan=False,
                ensure_ascii=False
            ).encode("utf-8")
        except (TypeError, ValueError) as exc:
            raise ValueError("Event data must contain valid JSON values.") from exc

        if len(encoded) > MAX_PAYLOAD_BYTES:
            raise ValueError("Event payload exceeds the size limit.")

    def subscribe(self, protocol: str = "websocket") -> Subscriber:
        if protocol not in {"websocket", "sse"}:
            raise ValueError("Supported protocols: websocket, sse.")

        with self._lock:
            subscriber_id = str(uuid.uuid4())
            subscriber = Subscriber(subscriber_id, protocol)
            self._subscribers[subscriber_id] = subscriber

            logging.info(
                "Subscriber connected: %s (%s)",
                subscriber_id,
                protocol
            )

            return subscriber

    def publish(
        self,
        event_type: str,
        data: dict[str, Any]
    ) -> Event:
        self.validate_event(event_type, data)

        with self._lock:
            event = Event(
                event_id=self._next_id,
                event_type=event_type,
                data=json.loads(json.dumps(data)),
                timestamp=time.time()
            )

            self._next_id += 1
            self._history.append(event)

            for subscriber in self._subscribers.values():
                subscriber.receive(event)

            logging.info("Published event %s", event.event_id)
            return event

    def replay(self, last_event_id: int = 0) -> list[Event]:
        if not isinstance(last_event_id, int) or last_event_id < 0:
            raise ValueError("Last event ID must be a non-negative integer.")

        with self._lock:
            return [
                event for event in self._history
                if event.event_id > last_event_id
            ]

    def unsubscribe(self, subscriber_id: str) -> bool:
        with self._lock:
            subscriber = self._subscribers.pop(subscriber_id, None)

            if subscriber is None:
                return False

            subscriber.close()
            logging.info("Subscriber disconnected: %s", subscriber_id)
            return True

    def heartbeat(self) -> str:
        return ": heartbeat\n\n"

    def statistics(self) -> dict[str, int]:
        with self._lock:
            return {
                "total_events": self._next_id - 1,
                "history_size": len(self._history),
                "active_subscribers": len(self._subscribers),
                "dropped_events": sum(
                    subscriber.dropped_events
                    for subscriber in self._subscribers.values()
                )
            }


def main() -> None:
    hub = EventStreamingHub()

    websocket_client = hub.subscribe("websocket")
    sse_client = hub.subscribe("sse")

    print("\nREAL-TIME EVENT STREAMING DEMONSTRATION")
    print("=" * 48)

    events = [
        ("system.status", {"status": "online"}),
        ("sensor.temperature", {"value": 26.5, "unit": "C"}),
        ("sensor.humidity", {"value": 62, "unit": "%"}),
        ("system.alert", {"level": "info", "message": "All systems operational"})
    ]

    for event_type, data in events:
        hub.publish(event_type, data)

    print("\nWEBSOCKET-STYLE JSON MESSAGES")
    print("-" * 48)

    while True:
        event = websocket_client.consume()
        if event is None:
            break
        print(event.to_json())

    print("\nSERVER-SENT EVENTS")
    print("-" * 48)

    while True:
        event = sse_client.consume()
        if event is None:
            break
        print(event.to_sse(), end="")

    print("\nHEARTBEAT")
    print(hub.heartbeat())

    print("EVENT REPLAY AFTER ID 2")
    for event in hub.replay(2):
        print(event.to_json())

    print("\nSTATISTICS")
    print(json.dumps(hub.statistics(), indent=2))

    hub.unsubscribe(websocket_client.subscriber_id)
    hub.unsubscribe(sse_client.subscriber_id)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nStreaming demonstration interrupted.")
    except Exception:
        logging.exception("Streaming application failed.")
        raise
