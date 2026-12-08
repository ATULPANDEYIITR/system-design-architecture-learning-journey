#!/usr/bin/env python3
"""
Docker Images and Containers: Container Lifecycle and Image Management

A self-contained container management simulator demonstrating:
- Image creation, tagging, versioning, and immutability
- Container creation and lifecycle transitions
- Image layers and content identifiers
- Resource limits and runtime configuration
- Port mappings and environment configuration
- Container health checks
- Image vulnerability policy evaluation
- Restart policies
- Container networking
- Persistent volumes
- Resource monitoring
- Audit events and failure handling

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import hashlib
import json
import logging
import re
import uuid

from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("container-manager")


class ContainerError(Exception):
    """Base exception for container operations."""


class ValidationError(ContainerError):
    """Invalid configuration or input."""


class StateError(ContainerError):
    """Invalid lifecycle transition."""


class ResourceError(ContainerError):
    """Insufficient available resources."""


class NotFoundError(ContainerError):
    """Requested resource does not exist."""


class ImageStatus(Enum):
    AVAILABLE = "available"
    DELETED = "deleted"


class ContainerState(Enum):
    CREATED = "created"
    RUNNING = "running"
    PAUSED = "paused"
    STOPPED = "stopped"
    RESTARTING = "restarting"
    REMOVED = "removed"
    FAILED = "failed"


class RestartPolicy(Enum):
    NO = "no"
    ALWAYS = "always"
    ON_FAILURE = "on-failure"
    UNLESS_STOPPED = "unless-stopped"


@dataclass(frozen=True)
class ImageLayer:
    content: str
    digest: str = field(init=False)
    size_bytes: int = field(init=False)

    def __post_init__(self):
        if not self.content:
            raise ValidationError("Image layer cannot be empty.")

        encoded = self.content.encode("utf-8")

        object.__setattr__(
            self,
            "digest",
            hashlib.sha256(encoded).hexdigest()
        )

        object.__setattr__(self, "size_bytes", len(encoded))


@dataclass
class Image:
    name: str
    tag: str
    layers: tuple[ImageLayer, ...]
    architecture: str = "amd64"
    os_type: str = "linux"
    vulnerability_count: int = 0
    status: ImageStatus = ImageStatus.AVAILABLE
    created_at: datetime = field(
        default_factory=lambda: datetime.now(timezone.utc)
    )
    digest: str = field(init=False)

    def __post_init__(self):
        validate_image_reference(self.name, self.tag)

        if not self.layers:
            raise ValidationError("An image requires at least one layer.")

        if self.vulnerability_count < 0:
            raise ValidationError("Invalid vulnerability count.")

        if not re.fullmatch(r"[a-zA-Z0-9_]+", self.architecture):
            raise ValidationError("Invalid architecture.")

        combined = "".join(layer.digest for layer in self.layers)

        object.__setattr__(
            self,
            "digest",
            hashlib.sha256(combined.encode()).hexdigest()
        )

    @property
    def size_bytes(self) -> int:
        return sum(layer.size_bytes for layer in self.layers)


@dataclass(frozen=True)
class ResourceLimits:
    cpu_cores: float
    memory_mb: int

    def __post_init__(self):
        if not 0 < self.cpu_cores <= 64:
            raise ValidationError("CPU allocation must be between 0 and 64.")

        if not 16 <= self.memory_mb <= 1048576:
            raise ValidationError("Memory must be between 16 MB and 1 TB.")


@dataclass(frozen=True)
class PortMapping:
    host_port: int
    container_port: int
    protocol: str = "tcp"

    def __post_init__(self):
        if not 1 <= self.host_port <= 65535:
            raise ValidationError("Invalid host port.")

        if not 1 <= self.container_port <= 65535:
            raise ValidationError("Invalid container port.")

        if self.protocol not in {"tcp", "udp"}:
            raise ValidationError("Unsupported protocol.")


@dataclass
class Volume:
    name: str
    data: dict[str, str] = field(default_factory=dict)

    def write(self, path: str, content: str) -> None:
        if not path.startswith("/") or ".." in path.split("/"):
            raise ValidationError("Invalid volume path.")

        self.data[path] = content

    def read(self, path: str) -> str:
        if path not in self.data:
            raise NotFoundError("Volume file not found.")

        return self.data[path]


@dataclass
class Container:
    container_id: str
    name: str
    image_digest: str
    image_reference: str
    resources: ResourceLimits
    ports: tuple[PortMapping, ...]
    environment: dict[str, str]
    volumes: list[str]
    restart_policy: RestartPolicy
    state: ContainerState = ContainerState.CREATED
    exit_code: int | None = None
    restart_count: int = 0
    health: str = "starting"
    created_at: datetime = field(
        default_factory=lambda: datetime.now(timezone.utc)
    )
    started_at: datetime | None = None
    stopped_at: datetime | None = None


def validate_image_reference(name: str, tag: str) -> None:
    if not re.fullmatch(
        r"[a-zA-Z0-9][a-zA-Z0-9._/-]{0,127}",
        name
    ):
        raise ValidationError("Invalid image name.")

    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}", tag):
        raise ValidationError("Invalid image tag.")


@dataclass
class HostResources:
    cpu_cores: float
    memory_mb: int

    def __post_init__(self):
        if self.cpu_cores <= 0 or self.memory_mb <= 0:
            raise ValidationError("Host resources must be positive.")


class ContainerManager:

    def __init__(
        self,
        host_resources: HostResources,
        maximum_vulnerabilities: int = 0
    ):
        self.host_resources = host_resources
        self.maximum_vulnerabilities = maximum_vulnerabilities

        self.images: dict[str, Image] = {}
        self.containers: dict[str, Container] = {}
        self.names: dict[str, str] = {}
        self.volumes: dict[str, Volume] = {}
        self.networks: dict[str, set[str]] = {}
        self.audit_log: list[dict[str, Any]] = {}

        self.used_cpu = 0.0
        self.used_memory = 0

    @staticmethod
    def image_key(name: str, tag: str) -> str:
        return f"{name}:{tag}"

    def record_event(self, action: str, resource: str, details: str):
        self.audit_log.append({
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "action": action,
            "resource": resource,
            "details": details
        })

    def build_image(
        self,
        name: str,
        tag: str,
        layer_contents: list[str],
        vulnerability_count: int = 0,
        architecture: str = "amd64"
    ) -> Image:

        key = self.image_key(name, tag)

        if key in self.images and self.images[key].status == ImageStatus.AVAILABLE:
            raise ContainerError(f"Image {key} already exists.")

        layers = tuple(ImageLayer(content) for content in layer_contents)

        image = Image(
            name=name,
            tag=tag,
            layers=layers,
            vulnerability_count=vulnerability_count,
            architecture=architecture
        )

        self.images[key] = image

        self.record_event("BUILD_IMAGE", key, image.digest)

        return image

    def tag_image(
        self,
        source_name: str,
        source_tag: str,
        target_name: str,
        target_tag: str
    ) -> None:

        source_key = self.image_key(source_name, source_tag)
        target_key = self.image_key(target_name, target_tag)

        source = self.get_image(source_key)

        if target_key in self.images and self.images[target_key].status == ImageStatus.AVAILABLE:
            raise ContainerError("Target image tag already exists.")

        # Tags refer to the same immutable image content.
        self.images[target_key] = Image(
            name=target_name,
            tag=target_tag,
            layers=source.layers,
            architecture=source.architecture,
            os_type=source.os_type,
            vulnerability_count=source.vulnerability_count
        )

        self.record_event("TAG_IMAGE", target_key, source.digest)

    def get_image(self, key: str) -> Image:
        image = self.images.get(key)

        if image is None or image.status != ImageStatus.AVAILABLE:
            raise NotFoundError(f"Image {key} not found.")

        return image

    def create_volume(self, name: str) -> Volume:
        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}", name):
            raise ValidationError("Invalid volume name.")

        if name in self.volumes:
            raise ContainerError("Volume already exists.")

        volume = Volume(name)
        self.volumes[name] = volume

        self.record_event("CREATE_VOLUME", name, "Persistent storage created")

        return volume

    def create_network(self, name: str) -> None:
        if name in self.networks:
            raise ContainerError("Network already exists.")

        self.networks[name] = set()

        self.record_event("CREATE_NETWORK", name, "Network created")

    def create_container(
        self,
        name: str,
        image_reference: str,
        resources: ResourceLimits,
        ports: tuple[PortMapping, ...] = (),
        environment: dict[str, str] | None = None,
        volumes: list[str] | None = None,
        restart_policy: RestartPolicy = RestartPolicy.NO
    ) -> Container:

        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}", name):
            raise ValidationError("Invalid container name.")

        if name in self.names:
            raise ContainerError("Container name already exists.")

        image = self.get_image(image_reference)

        if image.vulnerability_count > self.maximum_vulnerabilities:
            raise ContainerError("Image rejected by vulnerability policy.")

        if image.architecture != "amd64":
            raise ContainerError("Host architecture compatibility failure.")

        environment = environment or {}
        volumes = volumes or []

        for key, value in environment.items():
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key):
                raise ValidationError("Invalid environment variable name.")

            if not isinstance(value, str) or len(value) > 4096:
                raise ValidationError("Invalid environment value.")

        for volume_name in volumes:
            if volume_name not in self.volumes:
                raise NotFoundError(f"Volume {volume_name} does not exist.")

        for existing in self.containers.values():
            if existing.state != ContainerState.REMOVED:
                for new_port in ports:
                    for old_port in existing.ports:
                        if (
                            new_port.host_port == old_port.host_port
                            and new_port.protocol == old_port.protocol
                        ):
                            raise ContainerError(
                                f"Host port {new_port.host_port} is occupied."
                            )

        container = Container(
            container_id=str(uuid.uuid4()),
            name=name,
            image_digest=image.digest,
            image_reference=image_reference,
            resources=resources,
            ports=ports,
            environment=environment.copy(),
            volumes=volumes.copy(),
            restart_policy=restart_policy
        )

        self.containers[container.container_id] = container
        self.names[name] = container.container_id

        self.record_event("CREATE_CONTAINER", name, image.digest)

        return container

    def get_container(self, identifier: str) -> Container:
        container_id = self.names.get(identifier, identifier)

        container = self.containers.get(container_id)

        if container is None or container.state == ContainerState.REMOVED:
            raise NotFoundError(f"Container {identifier} not found.")

        return container

    def start_container(self, identifier: str) -> Container:
        container = self.get_container(identifier)

        if container.state not in {
            ContainerState.CREATED,
            ContainerState.STOPPED,
            ContainerState.FAILED
        }:
            raise StateError("Container cannot be started from current state.")

        limits = container.resources

        if self.used_cpu + limits.cpu_cores > self.host_resources.cpu_cores:
            raise ResourceError("Insufficient CPU resources.")

        if self.used_memory + limits.memory_mb > self.host_resources.memory_mb:
            raise ResourceError("Insufficient memory.")

        self.used_cpu += limits.cpu_cores
        self.used_memory += limits.memory_mb

        container.state = ContainerState.RUNNING
        container.started_at = datetime.now(timezone.utc)
        container.stopped_at = None
        container.exit_code = None
        container.health = "healthy"

        self.record_event("START_CONTAINER", container.name, "Running")

        return container

    def stop_container(self, identifier: str, exit_code: int = 0) -> Container:
        container = self.get_container(identifier)

        if container.state not in {
            ContainerState.RUNNING,
            ContainerState.PAUSED
        }:
            raise StateError("Only running or paused containers can stop.")

        if not 0 <= exit_code <= 255:
            raise ValidationError("Invalid process exit code.")

        self._release_resources(container)

        container.state = (
            ContainerState.STOPPED if exit_code == 0
            else ContainerState.FAILED
        )

        container.exit_code = exit_code
        container.stopped_at = datetime.now(timezone.utc)
        container.health = "stopped"

        self.record_event("STOP_CONTAINER", container.name, str(exit_code))

        return container

    def _release_resources(self, container: Container) -> None:
        self.used_cpu -= container.resources.cpu_cores
        self.used_memory -= container.resources.memory_mb

        if abs(self.used_cpu) < 1e-9:
            self.used_cpu = 0.0

        if self.used_memory < 0:
            self.used_memory = 0

    def pause_container(self, identifier: str) -> None:
        container = self.get_container(identifier)

        if container.state != ContainerState.RUNNING:
            raise StateError("Only running containers can be paused.")

        container.state = ContainerState.PAUSED

        self.record_event("PAUSE_CONTAINER", container.name, "Paused")

    def unpause_container(self, identifier: str) -> None:
        container = self.get_container(identifier)

        if container.state != ContainerState.PAUSED:
            raise StateError("Only paused containers can be resumed.")

        container.state = ContainerState.RUNNING

        self.record_event("UNPAUSE_CONTAINER", container.name, "Running")

    def restart_container(self, identifier: str) -> Container:
        container = self.get_container(identifier)

        if container.state not in {
            ContainerState.STOPPED,
            ContainerState.FAILED
        }:
            raise StateError("Container must be stopped before restart.")

        container.state = ContainerState.RESTARTING
        container.restart_count += 1

        self.record_event(
            "RESTART_CONTAINER",
            container.name,
            str(container.restart_count)
        )

        return self.start_container(identifier)

    def simulate_process_exit(
        self,
        identifier: str,
        exit_code: int
    ) -> Container:

        container = self.stop_container(identifier, exit_code)

        policy = container.restart_policy

        should_restart = (
            policy == RestartPolicy.ALWAYS
            or (
                policy == RestartPolicy.ON_FAILURE
                and exit_code != 0
            )
            or (
                policy == RestartPolicy.UNLESS_STOPPED
                and exit_code != 0
            )
        )

        if should_restart:
            return self.restart_container(identifier)

        return container

    def remove_container(self, identifier: str) -> None:
        container = self.get_container(identifier)

        if container.state in {
            ContainerState.RUNNING,
            ContainerState.PAUSED
        }:
            self._release_resources(container)

        container.state = ContainerState.REMOVED
        container.health = "removed"

        self.names.pop(container.name, None)

        for members in self.networks.values():
            members.discard(container.container_id)

        self.record_event("REMOVE_CONTAINER", container.name, "Removed")

    def remove_image(self, image_reference: str) -> None:
        image = self.get_image(image_reference)

        for container in self.containers.values():
            if (
                container.image_digest == image.digest
                and container.state != ContainerState.REMOVED
            ):
                raise ContainerError("Image is referenced by a container.")

        image.status = ImageStatus.DELETED

        self.record_event("REMOVE_IMAGE", image_reference, image.digest)

    def connect_network(self, identifier: str, network: str) -> None:
        container = self.get_container(identifier)

        if network not in self.networks:
            raise NotFoundError("Network does not exist.")

        self.networks[network].add(container.container_id)

        self.record_event("CONNECT_NETWORK", container.name, network)

    def health_check(self, identifier: str, healthy: bool) -> str:
        container = self.get_container(identifier)

        if container.state != ContainerState.RUNNING:
            raise StateError("Health checks require a running container.")

        container.health = "healthy" if healthy else "unhealthy"

        self.record_event(
            "HEALTH_CHECK",
            container.name,
            container.health
        )

        return container.health

    def inspect_container(self, identifier: str) -> dict[str, Any]:
        container = self.get_container(identifier)

        return {
            "id": container.container_id,
            "name": container.name,
            "image": container.image_reference,
            "image_digest": container.image_digest,
            "state": container.state.value,
            "health": container.health,
            "cpu_cores": container.resources.cpu_cores,
            "memory_mb": container.resources.memory_mb,
            "restart_count": container.restart_count,
            "exit_code": container.exit_code,
            "ports": [
                {
                    "host": p.host_port,
                    "container": p.container_port,
                    "protocol": p.protocol
                }
                for p in container.ports
            ]
        }

    def system_report(self) -> dict[str, Any]:
        active = [
            c for c in self.containers.values()
            if c.state in {ContainerState.RUNNING, ContainerState.PAUSED}
        ]

        return {
            "total_images": sum(
                i.status == ImageStatus.AVAILABLE
                for i in self.images.values()
            ),
            "total_containers": sum(
                c.state != ContainerState.REMOVED
                for c in self.containers.values()
            ),
            "running_containers": len(active),
            "cpu_used": round(self.used_cpu, 2),
            "cpu_capacity": self.host_resources.cpu_cores,
            "memory_used_mb": self.used_memory,
            "memory_capacity_mb": self.host_resources.memory_mb,
            "volumes": len(self.volumes),
            "networks": len(self.networks)
        }

    def export_audit_log(self, filename: str) -> None:
        path = Path(filename)

        if path.name != filename or path.suffix != ".json":
            raise ValidationError("Use a local JSON filename.")

        path.write_text(
            json.dumps(self.audit_log, indent=2),
            encoding="utf-8"
        )


def demonstrate() -> None:
    manager = ContainerManager(
        HostResources(cpu_cores=8, memory_mb=16384),
        maximum_vulnerabilities=0
    )

    image = manager.build_image(
        name="company/api",
        tag="1.0.0",
        layer_contents=[
            "python:3.13-slim",
            "install application dependencies",
            "application source code"
        ]
    )

    print("Image digest:", image.digest)
    print("Image size:", image.size_bytes, "bytes")

    manager.tag_image(
        "company/api",
        "1.0.0",
        "company/api",
        "stable"
    )

    manager.create_volume("api-data")
    manager.create_network("backend")

    manager.volumes["api-data"].write(
        "/data/config.json",
        '{"environment":"production"}'
    )

    container = manager.create_container(
        name="api-service",
        image_reference="company/api:stable",
        resources=ResourceLimits(2.0, 1024),
        ports=(PortMapping(8080, 8000),),
        environment={
            "APP_ENV": "production",
            "LOG_LEVEL": "INFO"
        },
        volumes=["api-data"],
        restart_policy=RestartPolicy.ON_FAILURE
    )

    manager.connect_network("api-service", "backend")

    manager.start_container("api-service")

    manager.health_check("api-service", True)

    print("\nContainer inspection:")
    print(json.dumps(
        manager.inspect_container("api-service"),
        indent=2
    ))

    manager.pause_container("api-service")
    manager.unpause_container("api-service")

    manager.simulate_process_exit("api-service", 1)

    print("\nAfter simulated failure and restart:")
    print(json.dumps(
        manager.inspect_container("api-service"),
        indent=2
    ))

    print("\nSystem report:")
    print(json.dumps(manager.system_report(), indent=2))

    manager.stop_container("api-service")
    manager.remove_container("api-service")

    print("\nFinal resource report:")
    print(json.dumps(manager.system_report(), indent=2))

    # Verify resource accounting and persistent storage.
    assert manager.used_cpu == 0
    assert manager.used_memory == 0

    assert manager.volumes["api-data"].read(
        "/data/config.json"
    ) == '{"environment":"production"}'

    # Invalid state transition must fail.
    try:
        manager.stop_container("api-service")
    except NotFoundError:
        print("Validation successful: removed container is unavailable.")

    # Vulnerable images must not pass the security policy.
    manager.build_image(
        "company/unsafe-api",
        "1.0",
        ["unsafe application"],
        vulnerability_count=3
    )

    try:
        manager.create_container(
            "unsafe-service",
            "company/unsafe-api:1.0",
            ResourceLimits(1, 512)
        )
    except ContainerError as exc:
        print("Security policy enforced:", exc)

    print("\nAll demonstration assertions passed.")


if __name__ == "__main__":
    demonstrate()
