#!/usr/bin/env python3
"""
Monitoring and Alerting System
Dashboards, Threshold Evaluation, Anomaly Detection, and Incident Management.

Python 3.10+
Standard-library implementation.
"""

from __future__ import annotations

import json
import logging
import math
import statistics
import time
import uuid

from collections import defaultdict, deque
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
logger = logging.getLogger("monitoring")


class Severity(str, Enum):
    INFO = "INFO"
    WARNING = "WARNING"
    CRITICAL = "CRITICAL"


class AlertState(str, Enum):
    FIRING = "FIRING"
    RESOLVED = "RESOLVED"


class IncidentState(str, Enum):
    OPEN = "OPEN"
    ACKNOWLEDGED = "ACKNOWLEDGED"
    INVESTIGATING = "INVESTIGATING"
    RESOLVED = "RESOLVED"


@dataclass(frozen=True)
class Metric:
    name: str
    value: float
    unit: str
    source: str
    timestamp: float = field(default_factory=time.time)
    tags: dict[str, str] = field(default_factory=dict)

    def __post_init__(self):
        if not self.name or not self.source:
            raise ValueError("Metric name and source are required")
        if not math.isfinite(self.value):
            raise ValueError("Metric value must be finite")
        if not math.isfinite(self.timestamp):
            raise ValueError("Invalid metric timestamp")


@dataclass(frozen=True)
class AlertRule:
    name: str
    metric_name: str
    operator: str
    threshold: float
    severity: Severity
    description: str
    duration_samples: int = 1
    enabled: bool = True

    def __post_init__(self):
        if self.operator not in {">", ">=", "<", "<=", "=="}:
            raise ValueError("Unsupported comparison operator")
        if not math.isfinite(self.threshold):
            raise ValueError("Threshold must be finite")
        if self.duration_samples < 1:
            raise ValueError("Duration must be positive")


@dataclass
class Alert:
    alert_id: str
    rule_name: str
    metric_name: str
    current_value: float
    threshold: float
    severity: Severity
    state: AlertState
    first_triggered: float
    last_updated: float


@dataclass
class Incident:
    incident_id: str
    title: str
    severity: Severity
    state: IncidentState
    alert_ids: set[str]
    created_at: float
    updated_at: float
    assigned_to: Optional[str] = None
    resolution: Optional[str] = None


class MetricStore:
    """Bounded in-memory time-series storage."""

    def __init__(self, max_samples: int = 1000):
        if max_samples < 1:
            raise ValueError("max_samples must be positive")
        self.max_samples = max_samples
        self.data: dict[str, deque[Metric]] = defaultdict(
            lambda: deque(maxlen=max_samples)
        )

    def add(self, metric: Metric):
        self.data[metric.name].append(metric)

    def latest(self, name: str) -> Optional[Metric]:
        values = self.data.get(name)
        return values[-1] if values else None

    def recent(self, name: str, count: int = 10) -> list[Metric]:
        if count < 1:
            raise ValueError("count must be positive")
        return list(self.data.get(name, []))[-count:]

    def statistics(self, name: str) -> dict:
        values = [m.value for m in self.data.get(name, [])]
        if not values:
            return {"count": 0}

        return {
            "count": len(values),
            "minimum": min(values),
            "maximum": max(values),
            "average": statistics.fmean(values),
            "median": statistics.median(values),
        }

    def metric_names(self) -> list[str]:
        return sorted(self.data)


class ThresholdEvaluator:
    """Evaluates static thresholds and sustained violations."""

    OPERATORS = {
        ">": lambda a, b: a > b,
        ">=": lambda a, b: a >= b,
        "<": lambda a, b: a < b,
        "<=": lambda a, b: a <= b,
        "==": lambda a, b: a == b,
    }

    def __init__(self, rules: list[AlertRule]):
        self.rules = {rule.name: rule for rule in rules}
        self.history: dict[str, deque[bool]] = defaultdict(deque)

        if len(self.rules) != len(rules):
            raise ValueError("Duplicate alert rule names")

    def evaluate(self, metric: Metric) -> list[AlertRule]:
        triggered = []

        for rule in self.rules.values():
            if not rule.enabled or rule.metric_name != metric.name:
                continue

            result = self.OPERATORS[rule.operator](
                metric.value, rule.threshold
            )

            history = self.history[rule.name]
            history.append(result)

            while len(history) > rule.duration_samples:
                history.popleft()

            if (
                len(history) == rule.duration_samples
                and all(history)
            ):
                triggered.append(rule)

        return triggered


class IncidentManager:
    """Correlates alerts into incidents and manages their lifecycle."""

    def __init__(self):
        self.alerts: dict[str, Alert] = {}
        self.incidents: dict[str, Incident] = {}
        self.active_by_rule: dict[str, str] = {}

    def process(self, rule: AlertRule, metric: Metric) -> Alert:
        now = metric.timestamp
        alert_id = self.active_by_rule.get(rule.name)

        if alert_id and alert_id in self.alerts:
            alert = self.alerts[alert_id]
            alert.current_value = metric.value
            alert.last_updated = now
            return alert

        alert = Alert(
            alert_id=str(uuid.uuid4()),
            rule_name=rule.name,
            metric_name=metric.name,
            current_value=metric.value,
            threshold=rule.threshold,
            severity=rule.severity,
            state=AlertState.FIRING,
            first_triggered=now,
            last_updated=now,
        )

        self.alerts[alert.alert_id] = alert
        self.active_by_rule[rule.name] = alert.alert_id

        incident = self._find_active_incident(rule)

        if incident is None:
            incident = Incident(
                incident_id=str(uuid.uuid4()),
                title=f"{rule.severity.value}: {rule.name}",
                severity=rule.severity,
                state=IncidentState.OPEN,
                alert_ids=set(),
                created_at=now,
                updated_at=now,
            )
            self.incidents[incident.incident_id] = incident

        incident.alert_ids.add(alert.alert_id)
        incident.updated_at = now

        return alert

    def _find_active_incident(
        self, rule: AlertRule
    ) -> Optional[Incident]:
        for incident in self.incidents.values():
            if (
                incident.state != IncidentState.RESOLVED
                and incident.severity == rule.severity
            ):
                return incident
        return None

    def resolve_alert(self, rule_name: str):
        alert_id = self.active_by_rule.pop(rule_name, None)

        if not alert_id:
            return

        alert = self.alerts[alert_id]
        alert.state = AlertState.RESOLVED
        alert.last_updated = time.time()

        for incident in self.incidents.values():
            if alert_id in incident.alert_ids:
                active = [
                    self.alerts[item]
                    for item in incident.alert_ids
                    if self.alerts[item].state == AlertState.FIRING
                ]

                if not active:
                    incident.state = IncidentState.RESOLVED
                    incident.updated_at = time.time()
                    incident.resolution = "All associated alerts resolved"

    def acknowledge(self, incident_id: str, operator: str):
        incident = self._get_incident(incident_id)

        if incident.state == IncidentState.RESOLVED:
            raise ValueError("Cannot acknowledge a resolved incident")

        if not operator.strip():
            raise ValueError("Operator is required")

        incident.state = IncidentState.ACKNOWLEDGED
        incident.assigned_to = operator
        incident.updated_at = time.time()

    def investigate(self, incident_id: str):
        incident = self._get_incident(incident_id)

        if incident.state not in {
            IncidentState.OPEN,
            IncidentState.ACKNOWLEDGED,
        }:
            raise ValueError("Invalid investigation transition")

        incident.state = IncidentState.INVESTIGATING
        incident.updated_at = time.time()

    def resolve_incident(self, incident_id: str, resolution: str):
        incident = self._get_incident(incident_id)

        if not resolution.strip():
            raise ValueError("Resolution details are required")

        if any(
            self.alerts[item].state == AlertState.FIRING
            for item in incident.alert_ids
        ):
            raise ValueError("Active alerts must be resolved first")

        incident.state = IncidentState.RESOLVED
        incident.resolution = resolution
        incident.updated_at = time.time()

    def _get_incident(self, incident_id: str) -> Incident:
        if incident_id not in self.incidents:
            raise KeyError("Incident not found")
        return self.incidents[incident_id]


class AnomalyDetector:
    """Simple rolling statistical anomaly detector."""

    def __init__(self, window: int = 10, z_threshold: float = 2.5):
        if window < 3 or z_threshold <= 0:
            raise ValueError("Invalid anomaly detector configuration")

        self.window = window
        self.z_threshold = z_threshold
        self.history: dict[str, deque[float]] = defaultdict(
            lambda: deque(maxlen=window)
        )

    def observe(self, metric: Metric) -> bool:
        history = self.history[metric.name]

        # Compare against historical values before adding the new value.
        if len(history) < 3:
            history.append(metric.value)
            return False

        mean = statistics.fmean(history)
        deviation = statistics.pstdev(history)

        anomaly = (
            deviation > 0
            and abs(metric.value - mean) / deviation > self.z_threshold
        )

        history.append(metric.value)
        return anomaly


class MonitoringSystem:
    def __init__(self, rules: list[AlertRule]):
        self.store = MetricStore()
        self.evaluator = ThresholdEvaluator(rules)
        self.incident_manager = IncidentManager()
        self.anomaly_detector = AnomalyDetector()

    def ingest(self, metric: Metric) -> list[Alert]:
        self.store.add(metric)
        generated = []

        triggered_rules = self.evaluator.evaluate(metric)

        for rule in triggered_rules:
            alert = self.incident_manager.process(rule, metric)
            generated.append(alert)

        if self.anomaly_detector.observe(metric):
            logger.warning(
                "Anomaly detected: %s=%s",
                metric.name,
                metric.value,
            )

        # Clear active alerts when their corresponding conditions recover.
        for rule in self.evaluator.rules.values():
            if rule.metric_name != metric.name or not rule.enabled:
                continue

            if rule not in triggered_rules:
                self.incident_manager.resolve_alert(rule.name)

        return generated

    def dashboard(self) -> dict:
        return {
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "metrics": {
                name: {
                    "latest": self.store.latest(name).value,
                    "unit": self.store.latest(name).unit,
                    "statistics": self.store.statistics(name),
                }
                for name in self.store.metric_names()
            },
            "active_alerts": sum(
                a.state == AlertState.FIRING
                for a in self.incident_manager.alerts.values()
            ),
            "open_incidents": sum(
                i.state != IncidentState.RESOLVED
                for i in self.incident_manager.incidents.values()
            ),
            "incidents": [
                {
                    "id": i.incident_id,
                    "title": i.title,
                    "severity": i.severity.value,
                    "state": i.state.value,
                    "alerts": len(i.alert_ids),
                    "assigned_to": i.assigned_to,
                }
                for i in self.incident_manager.incidents.values()
            ],
        }

    def export_dashboard(self, filename: str):
        path = Path(filename)

        if path.suffix.lower() != ".json":
            raise ValueError("Dashboard export must use JSON format")

        # Do not accept arbitrary user-controlled paths in production.
        path.write_text(
            json.dumps(self.dashboard(), indent=2),
            encoding="utf-8",
        )


def create_system() -> MonitoringSystem:
    rules = [
        AlertRule(
            name="High CPU Usage",
            metric_name="cpu_usage",
            operator=">",
            threshold=85,
            severity=Severity.CRITICAL,
            description="CPU utilization exceeded 85%",
            duration_samples=2,
        ),
        AlertRule(
            name="High Memory Usage",
            metric_name="memory_usage",
            operator=">",
            threshold=90,
            severity=Severity.WARNING,
            description="Memory utilization exceeded 90%",
            duration_samples=2,
        ),
        AlertRule(
            name="High API Latency",
            metric_name="api_latency",
            operator=">",
            threshold=500,
            severity=Severity.CRITICAL,
            description="API response latency exceeded 500 ms",
            duration_samples=2,
        ),
    ]

    return MonitoringSystem(rules)


def run_demo():
    system = create_system()

    observations = [
        ("cpu_usage", 45, "%"),
        ("memory_usage", 55, "%"),
        ("api_latency", 120, "ms"),
        ("cpu_usage", 91, "%"),
        ("cpu_usage", 93, "%"),
        ("memory_usage", 94, "%"),
        ("memory_usage", 96, "%"),
        ("api_latency", 650, "ms"),
        ("api_latency", 720, "ms"),
        ("cpu_usage", 55, "%"),
        ("memory_usage", 60, "%"),
        ("api_latency", 150, "ms"),
    ]

    for name, value, unit in observations:
        metric = Metric(
            name=name,
            value=value,
            unit=unit,
            source="production-api-01",
            tags={"environment": "production"},
        )

        alerts = system.ingest(metric)

        for alert in alerts:
            logger.warning(
                "ALERT %s: %s=%s, threshold=%s",
                alert.severity.value,
                alert.metric_name,
                alert.current_value,
                alert.threshold,
            )

    print("\nMONITORING DASHBOARD")
    print(json.dumps(system.dashboard(), indent=2))

    system.export_dashboard("monitoring_dashboard.json")

    # Demonstrate incident acknowledgement and investigation.
    manager = system.incident_manager

    for incident in manager.incidents.values():
        if incident.state == IncidentState.OPEN:
            manager.acknowledge(incident.incident_id, "operations-team")
            manager.investigate(incident.incident_id)
            break


def run_tests():
    metric = Metric("cpu", 90, "%", "test-host")
    assert metric.value == 90

    store = MetricStore(max_samples=3)

    for value in [10, 20, 30, 40]:
        store.add(Metric("cpu", value, "%", "test-host"))

    assert len(store.recent("cpu", 10)) == 3
    assert store.latest("cpu").value == 40

    rule = AlertRule(
        name="CPU Alert",
        metric_name="cpu",
        operator=">",
        threshold=80,
        severity=Severity.CRITICAL,
        description="CPU threshold",
        duration_samples=2,
    )

    evaluator = ThresholdEvaluator([rule])

    assert evaluator.evaluate(
        Metric("cpu", 90, "%", "test-host")
    ) == []

    assert len(evaluator.evaluate(
        Metric("cpu", 95, "%", "test-host")
    )) == 1

    try:
        Metric("cpu", float("nan"), "%", "test-host")
        raise AssertionError("NaN should be rejected")
    except ValueError:
        pass

    print("All monitoring tests passed.")


if __name__ == "__main__":
    run_tests()
    run_demo()
