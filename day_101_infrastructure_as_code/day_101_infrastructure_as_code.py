#!/usr/bin/env python3
"""
Infrastructure as Code (IaC): Terraform and Declarative Infrastructure.

Implements:
- Declarative infrastructure configuration
- Resource dependency graphs
- Infrastructure planning
- Create, update, delete and replace operations
- Infrastructure state management
- Drift detection
- Idempotent execution
- Dependency-aware provisioning
- Configuration validation
- Simulated infrastructure provider
- JSON state persistence
- Unit-style assertions
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import tempfile
import uuid

from dataclasses import dataclass, field, asdict
from enum import Enum
from pathlib import Path
from typing import Any

logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

logger = logging.getLogger("iac")

class ResourceType(str, Enum):
    NETWORK = "network"
    SECURITY_GROUP = "security_group"
    INSTANCE = "instance"
    DATABASE = "database"
    STORAGE = "storage"

class Action(str, Enum):
    CREATE = "create"
    UPDATE = "update"
    DELETE = "delete"
    REPLACE = "replace"
    NO_OP = "no_op"

@dataclass
class Resource:
    name: str
    resource_type: ResourceType
    properties: dict[str, Any]
    depends_on: list[str] = field(default_factory=list)
    immutable_properties: list[str] = field(default_factory=list)

    def validate(self) -> None:
        if not self.name or not self.name.replace("_", "").isalnum():
            raise ValueError(f"Invalid resource name: {self.name}")

        if not isinstance(self.properties, dict):
            raise ValueError("Resource properties must be a dictionary")

        if not isinstance(self.depends_on, list):
            raise ValueError("depends_on must be a list")

        for dependency in self.depends_on:
            if dependency == self.name:
                raise ValueError("A resource cannot depend on itself")

        if self.resource_type == ResourceType.INSTANCE:
            if not self.properties.get("instance_type"):
                raise ValueError("Instance type is required")

        if self.resource_type == ResourceType.DATABASE:
            password = self.properties.get("password")
            if password is not None:
                raise ValueError(
                    "Database passwords must not be stored in infrastructure state"
                )

@dataclass
class PlannedChange:
    resource_name: str
    action: Action
    previous: dict[str, Any] | None
    desired: dict[str, Any] | None
    reason: str

@dataclass
class InfrastructureState:
    version: int = 1
    resources: dict[str, dict[str, Any]] = field(default_factory=dict)

    def save(self, filename: Path) -> None:
        filename.parent.mkdir(parents=True, exist_ok=True)

        content = json.dumps(
            asdict(self),
            indent=2,
            sort_keys=True
        )

        # Atomic replacement prevents partially written state files.
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=filename.parent,
            delete=False
        ) as temporary:
            temporary.write(content)
            temporary.flush()
            os.fsync(temporary.fileno())
            temporary_path = Path(temporary.name)

        try:
            os.replace(temporary_path, filename)
        finally:
            temporary_path.unlink(missing_ok=True)

    @classmethod
    def load(cls, filename: Path) -> InfrastructureState:
        if not filename.exists():
            return cls()

        data = json.loads(filename.read_text(encoding="utf-8"))

        if data.get("version") != 1:
            raise ValueError("Unsupported infrastructure state version")

        resources = data.get("resources")

        if not isinstance(resources, dict):
            raise ValueError("Invalid infrastructure state")

        return cls(
            version=data["version"],
            resources=resources
        )

class InfrastructureConfiguration:
    def __init__(self, resources: list[Resource]):
        self.resources = {resource.name: resource for resource in resources}

        if len(self.resources) != len(resources):
            raise ValueError("Duplicate resource names")

        for resource in resources:
            resource.validate()

        self.validate_dependencies()

    def validate_dependencies(self) -> None:
        for resource in self.resources.values():
            for dependency in resource.depends_on:
                if dependency not in self.resources:
                    raise ValueError(
                        f"Unknown dependency: {dependency}"
                    )

        self.deployment_order()

    def deployment_order(self) -> list[str]:
        visited: set[str] = set()
        active: set[str] = set()
        ordered: list[str] = []

        def visit(name: str) -> None:
            if name in active:
                raise ValueError(
                    f"Circular dependency detected at {name}"
                )

            if name in visited:
                return

            active.add(name)

            for dependency in self.resources[name].depends_on:
                visit(dependency)

            active.remove(name)
            visited.add(name)
            ordered.append(name)

        for name in sorted(self.resources):
            visit(name)

        return ordered

class InfrastructureProvider:
    """
    Local simulated provider.

    A real provider would call cloud APIs and use remote state locking.
    """

    def __init__(self):
        self.actual: dict[str, dict[str, Any]] = {}

    def create(
        self,
        name: str,
        properties: dict[str, Any]
    ) -> None:
        if name in self.actual:
            raise RuntimeError(f"Resource already exists: {name}")

        self.actual[name] = {
            "id": str(uuid.uuid4()),
            "properties": dict(properties)
        }

    def update(
        self,
        name: str,
        properties: dict[str, Any]
    ) -> None:
        if name not in self.actual:
            raise RuntimeError(f"Resource does not exist: {name}")

        self.actual[name]["properties"] = dict(properties)

    def delete(self, name: str) -> None:
        if name not in self.actual:
            raise RuntimeError(f"Resource does not exist: {name}")

        del self.actual[name]

    def inspect(self, name: str) -> dict[str, Any] | None:
        resource = self.actual.get(name)
        return dict(resource) if resource else None

    def inject_drift(
        self,
        name: str,
        property_name: str,
        value: Any
    ) -> None:
        if name not in self.actual:
            raise KeyError(name)

        self.actual[name]["properties"][property_name] = value

class InfrastructureEngine:
    def __init__(
        self,
        configuration: InfrastructureConfiguration,
        state: InfrastructureState,
        provider: InfrastructureProvider
    ):
        self.configuration = configuration
        self.state = state
        self.provider = provider

    def plan(self) -> list[PlannedChange]:
        changes = []

        for name in self.configuration.deployment_order():
            resource = self.configuration.resources[name]
            desired = resource.properties
            current = self.state.resources.get(name)

            if current is None:
                changes.append(PlannedChange(
                    name,
                    Action.CREATE,
                    None,
                    desired,
                    "Resource is absent from state"
                ))
                continue

            old_properties = current["properties"]

            if old_properties == desired:
                changes.append(PlannedChange(
                    name,
                    Action.NO_OP,
                    old_properties,
                    desired,
                    "Configuration matches state"
                ))
                continue

            immutable_changed = any(
                old_properties.get(key) != desired.get(key)
                for key in resource.immutable_properties
            )

            changes.append(PlannedChange(
                name,
                Action.REPLACE if immutable_changed else Action.UPDATE,
                old_properties,
                desired,
                "Immutable property changed"
                if immutable_changed
                else "Configuration changed"
            ))

        for name in sorted(
            set(self.state.resources) - set(self.configuration.resources)
        ):
            changes.append(PlannedChange(
                name,
                Action.DELETE,
                self.state.resources[name]["properties"],
                None,
                "Resource removed from configuration"
            ))

        return changes

    def detect_drift(self) -> list[str]:
        drift = []

        for name, state_resource in self.state.resources.items():
            actual = self.provider.inspect(name)

            if actual is None:
                drift.append(f"{name}: missing from provider")
                continue

            if actual["properties"] != state_resource["properties"]:
                drift.append(f"{name}: actual properties differ from state")

        return drift

    def apply(self, changes: list[PlannedChange]) -> None:
        """
        Apply planned changes to the simulated provider.

        The operation stops on failure. A production implementation
        must also support remote locking and recovery from partial applies.
        """

        # Delete dependent resources before their dependencies.
        deletion_order = list(reversed(
            self.configuration.deployment_order()
        ))

        ordered_changes = [
            change for change in changes
            if change.action != Action.DELETE
        ]

        deletion_changes = {
            change.resource_name: change
            for change in changes
            if change.action == Action.DELETE
        }

        ordered_changes.extend(
            deletion_changes[name]
            for name in deletion_order
            if name in deletion_changes
        )

        for change in ordered_changes:
            name = change.resource_name

            if change.action == Action.NO_OP:
                continue

            if change.action == Action.CREATE:
                self.provider.create(name, change.desired)

            elif change.action == Action.UPDATE:
                self.provider.update(name, change.desired)

            elif change.action == Action.DELETE:
                self.provider.delete(name)
                self.state.resources.pop(name, None)
                continue

            elif change.action == Action.REPLACE:
                # The simulation uses delete-and-create replacement.
                self.provider.delete(name)
                self.provider.create(name, change.desired)

            self.state.resources[name] = {
                "id": self.provider.actual[name]["id"],
                "properties": dict(change.desired)
            }

            logger.info("%s: %s", change.action.value, name)

def build_example_configuration() -> InfrastructureConfiguration:
    resources = [
        Resource(
            name="production_network",
            resource_type=ResourceType.NETWORK,
            properties={
                "cidr": "10.0.0.0/16",
                "region": "ap-south-1"
            },
            immutable_properties=["cidr"]
        ),
        Resource(
            name="application_security",
            resource_type=ResourceType.SECURITY_GROUP,
            properties={
                "inbound_ports": [443],
                "outbound": True
            },
            depends_on=["production_network"]
        ),
        Resource(
            name="application_server",
            resource_type=ResourceType.INSTANCE,
            properties={
                "instance_type": "t3.medium",
                "operating_system": "linux",
                "monitoring": True
            },
            depends_on=[
                "production_network",
                "application_security"
            ],
            immutable_properties=["operating_system"]
        ),
        Resource(
            name="application_database",
            resource_type=ResourceType.DATABASE,
            properties={
                "engine": "postgresql",
                "version": "17",
                "storage_gb": 100,
                "encryption": True
            },
            depends_on=["production_network"]
        ),
        Resource(
            name="application_storage",
            resource_type=ResourceType.STORAGE,
            properties={
                "versioning": True,
                "encryption": True,
                "public_access": False
            }
        )
    ]

    return InfrastructureConfiguration(resources)

def display_plan(changes: list[PlannedChange]) -> None:
    print("\nINFRASTRUCTURE PLAN")
    print("-" * 75)

    for change in changes:
        print(
            f"{change.action.value.upper():10} "
            f"{change.resource_name:25} "
            f"{change.reason}"
        )

    counts = {
        action.value: sum(
            change.action == action for change in changes
        )
        for action in Action
    }

    print("\nPLAN COUNTS")
    print(json.dumps(counts, indent=2))

def run_tests() -> None:
    configuration = build_example_configuration()

    assert len(configuration.resources) == 5

    order = configuration.deployment_order()

    assert order.index("production_network") < order.index(
        "application_server"
    )

    provider = InfrastructureProvider()
    state = InfrastructureState()

    engine = InfrastructureEngine(
        configuration,
        state,
        provider
    )

    first_plan = engine.plan()

    assert len(first_plan) == 5
    assert all(
        change.action == Action.CREATE
        for change in first_plan
    )

    engine.apply(first_plan)

    assert len(state.resources) == 5
    assert all(
        change.action == Action.NO_OP
        for change in engine.plan()
    )

    provider.inject_drift(
        "application_server",
        "monitoring",
        False
    )

    assert engine.detect_drift()

    drift = engine.detect_drift()
    assert any("application_server" in item for item in drift)

    # Desired state remains authoritative.
    engine.apply(engine.plan())

    assert not engine.detect_drift()

    try:
        InfrastructureConfiguration([
            Resource(
                "a",
                ResourceType.NETWORK,
                {},
                depends_on=["b"]
            ),
            Resource(
                "b",
                ResourceType.NETWORK,
                {},
                depends_on=["a"]
            )
        ])
    except ValueError:
        pass
    else:
        raise AssertionError("Circular dependency was not detected")

    print("\nAll infrastructure assertions passed.")

def main() -> None:
    parser = argparse.ArgumentParser(
        description="Declarative Infrastructure Management Simulator"
    )

    parser.add_argument(
        "--state",
        type=Path,
        default=Path("infrastructure-state.json")
    )

    parser.add_argument(
        "--tests",
        action="store_true"
    )

    args = parser.parse_args()

    if args.tests:
        run_tests()
        return

    configuration = build_example_configuration()
    state = InfrastructureState.load(args.state)
    provider = InfrastructureProvider()

    # Reconstruct the simulated provider from persisted state.
    provider.actual = {
        name: dict(resource)
        for name, resource in state.resources.items()
    }

    engine = InfrastructureEngine(
        configuration,
        state,
        provider
    )

    changes = engine.plan()
    display_plan(changes)

    print("\nDRIFT DETECTION")
    drift = engine.detect_drift()

    print("\n".join(drift) if drift else "No drift detected.")

    engine.apply(changes)
    state.save(args.state)

    print(f"\nState saved to {args.state.resolve()}")

if __name__ == "__main__":
    main()
