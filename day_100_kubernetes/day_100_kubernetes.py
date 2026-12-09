#!/usr/bin/env python3
"""
Kubernetes Workload Lifecycle Simulator
========================================
Models:
- Pods and container states
- Deployments and ReplicaSets
- Services and label-based discovery
- Rolling updates and rollbacks
- Readiness and liveness probes
- Horizontal scaling
- Resource requests and limits
- Scheduling and node capacity
- Failure recovery and self-healing
- Cluster validation and operational reporting

Python 3.10+
Standard library only.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from collections import defaultdict
from typing import Optional
import json
import logging
import math
import time
import uuid


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("kubernetes-simulator")


class KubernetesError(Exception):
    """Base exception for cluster operations."""


class ValidationError(KubernetesError):
    pass


class SchedulingError(KubernetesError):
    pass


class ResourceError(KubernetesError):
    pass


class NotFoundError(KubernetesError):
    pass


class PodPhase(str, Enum):
    PENDING = "Pending"
    RUNNING = "Running"
    SUCCEEDED = "Succeeded"
    FAILED = "Failed"
    UNKNOWN = "Unknown"


class ContainerState(str, Enum):
    WAITING = "Waiting"
    RUNNING = "Running"
    TERMINATED = "Terminated"


class DeploymentStrategy(str, Enum):
    ROLLING_UPDATE = "RollingUpdate"
    RECREATE = "Recreate"


@dataclass
class ResourceRequirements:
    cpu_request: float = 0.1
    memory_request: int = 128
    cpu_limit: float = 0.5
    memory_limit: int = 512

    def validate(self) -> None:
        if not all(math.isfinite(v) for v in (
            self.cpu_request, self.cpu_limit
        )):
            raise ValidationError("CPU values must be finite")

        if self.cpu_request <= 0 or self.cpu_limit <= 0:
            raise ValidationError("CPU values must be positive")

        if self.memory_request <= 0 or self.memory_limit <= 0:
            raise ValidationError("Memory values must be positive")

        if self.cpu_request > self.cpu_limit:
            raise ValidationError("CPU request exceeds CPU limit")

        if self.memory_request > self.memory_limit:
            raise ValidationError("Memory request exceeds memory limit")


@dataclass
class Node:
    name: str
    cpu_capacity: float
    memory_capacity: int
    labels: dict[str, str] = field(default_factory=dict)
    allocated_cpu: float = 0.0
    allocated_memory: int = 0

    def can_schedule(self, resources: ResourceRequirements) -> bool:
        return (
            self.allocated_cpu + resources.cpu_request <= self.cpu_capacity
            and self.allocated_memory + resources.memory_request
            <= self.memory_capacity
        )

    def allocate(self, resources: ResourceRequirements) -> None:
        if not self.can_schedule(resources):
            raise SchedulingError(f"Insufficient capacity on {self.name}")

        self.allocated_cpu += resources.cpu_request
        self.allocated_memory += resources.memory_request

    def release(self, resources: ResourceRequirements) -> None:
        self.allocated_cpu = max(
            0.0, self.allocated_cpu - resources.cpu_request
        )
        self.allocated_memory = max(
            0, self.allocated_memory - resources.memory_request
        )


@dataclass
class Container:
    name: str
    image: str
    state: ContainerState = ContainerState.WAITING
    restart_count: int = 0
    ready: bool = False
    liveness_failures: int = 0
    readiness_failures: int = 0

    def validate(self) -> None:
        if not self.name or not self.image:
            raise ValidationError("Container name and image are required")

        if len(self.image) > 512:
            raise ValidationError("Container image reference is too long")

    def start(self) -> None:
        self.state = ContainerState.RUNNING
        self.ready = True
        self.liveness_failures = 0
        self.readiness_failures = 0

    def restart(self) -> None:
        self.restart_count += 1
        self.start()

    def fail_liveness_probe(self, threshold: int = 3) -> None:
        self.liveness_failures += 1

        if self.liveness_failures >= threshold:
            self.restart()


@dataclass
class Pod:
    name: str
    namespace: str
    labels: dict[str, str]
    container: Container
    resources: ResourceRequirements
    phase: PodPhase = PodPhase.PENDING
    node_name: Optional[str] = None
    creation_time: float = field(default_factory=time.time)
    owner_deployment: Optional[str] = None
    revision: int = 1

    @property
    def ready(self) -> bool:
        return (
            self.phase == PodPhase.RUNNING
            and self.container.ready
            and self.container.state == ContainerState.RUNNING
        )


@dataclass
class Deployment:
    name: str
    namespace: str
    labels: dict[str, str]
    replicas: int
    image: str
    resources: ResourceRequirements
    strategy: DeploymentStrategy = DeploymentStrategy.ROLLING_UPDATE
    max_surge: int = 1
    max_unavailable: int = 0
    revision: int = 1
    available: bool = True
    selector: dict[str, str] = field(default_factory=dict)
    history: list[str] = field(default_factory=list)

    def validate(self) -> None:
        if not self.name or not self.namespace or not self.image:
            raise ValidationError("Deployment identity and image are required")

        if self.replicas < 0:
            raise ValidationError("Replica count cannot be negative")

        if self.max_surge < 0 or self.max_unavailable < 0:
            raise ValidationError("Rolling update values cannot be negative")

        if not self.selector:
            raise ValidationError("Deployment selector cannot be empty")

        if any(self.labels.get(k) != v for k, v in self.selector.items()):
            raise ValidationError("Deployment selector must match template labels")

        if self.max_surge == 0 and self.max_unavailable == 0:
            raise ValidationError(
                "At least one rolling update allowance must be positive"
            )

        self.resources.validate()


@dataclass
class Service:
    name: str
    namespace: str
    selector: dict[str, str]
    port: int
    target_port: int
    service_type: str = "ClusterIP"

    def validate(self) -> None:
        if not self.selector:
            raise ValidationError("Service selector cannot be empty")

        if not (1 <= self.port <= 65535):
            raise ValidationError("Invalid service port")

        if not (1 <= self.target_port <= 65535):
            raise ValidationError("Invalid target port")

        if self.service_type not in {
            "ClusterIP", "NodePort", "LoadBalancer"
        }:
            raise ValidationError("Unsupported service type")


class KubernetesCluster:
    def __init__(self, name: str):
        self.name = name
        self.nodes: dict[str, Node] = {}
        self.pods: dict[str, Pod] = {}
        self.deployments: dict[str, Deployment] = {}
        self.services: dict[str, Service] = {}
        self.events: list[dict] = []

    def _record(self, action: str, resource: str, details: dict) -> None:
        self.events.append({
            "timestamp": time.time(),
            "action": action,
            "resource": resource,
            "details": details
        })

    @staticmethod
    def key(namespace: str, name: str) -> str:
        return f"{namespace}/{name}"

    def add_node(self, node: Node) -> None:
        if node.name in self.nodes:
            raise ValidationError("Node already exists")

        if node.cpu_capacity <= 0 or node.memory_capacity <= 0:
            raise ValidationError("Node capacities must be positive")

        self.nodes[node.name] = node
        self._record("NODE_ADDED", node.name, {})

    def _schedule(self, pod: Pod) -> None:
        # Best-fit scheduling reduces fragmentation of remaining capacity.
        candidates = [
            node for node in self.nodes.values()
            if node.can_schedule(pod.resources)
        ]

        if not candidates:
            raise SchedulingError(
                f"No node has sufficient resources for {pod.name}"
            )

        candidates.sort(
            key=lambda n: (
                (n.cpu_capacity - n.allocated_cpu - pod.resources.cpu_request)
                / n.cpu_capacity
                + (n.memory_capacity - n.allocated_memory
                   - pod.resources.memory_request) / n.memory_capacity
            )
        )

        node = candidates[0]
        node.allocate(pod.resources)
        pod.node_name = node.name
        pod.phase = PodPhase.RUNNING
        pod.container.start()

        self._record(
            "POD_SCHEDULED",
            pod.name,
            {"node": node.name}
        )

    def _release_pod(self, pod: Pod) -> None:
        if pod.node_name:
            node = self.nodes.get(pod.node_name)
            if node:
                node.release(pod.resources)

        pod.node_name = None

    def create_deployment(self, deployment: Deployment) -> None:
        deployment.validate()
        key = self.key(deployment.namespace, deployment.name)

        if key in self.deployments:
            raise ValidationError("Deployment already exists")

        self.deployments[key] = deployment

        try:
            self._reconcile(deployment)
        except Exception:
            self.deployments.pop(key, None)
            for pod in list(self.pods.values()):
                if pod.owner_deployment == key:
                    self._release_pod(pod)
                    self.pods.pop(pod.name, None)
            raise

        self._record(
            "DEPLOYMENT_CREATED",
            key,
            {"replicas": deployment.replicas}
        )

    def _create_pod(self, deployment: Deployment) -> Pod:
        key = self.key(deployment.namespace, deployment.name)

        pod = Pod(
            name=f"{deployment.name}-{uuid.uuid4().hex[:8]}",
            namespace=deployment.namespace,
            labels=dict(deployment.labels),
            container=Container(
                name="application",
                image=deployment.image
            ),
            resources=deployment.resources,
            owner_deployment=key,
            revision=deployment.revision
        )

        self._schedule(pod)
        self.pods[pod.name] = pod
        return pod

    def deployment_pods(
        self,
        deployment: Deployment
    ) -> list[Pod]:
        key = self.key(deployment.namespace, deployment.name)

        return [
            pod for pod in self.pods.values()
            if pod.owner_deployment == key
        ]

    def _reconcile(self, deployment: Deployment) -> None:
        current = self.deployment_pods(deployment)

        while len(current) < deployment.replicas:
            current.append(self._create_pod(deployment))

        while len(current) > deployment.replicas:
            pod = current.pop()
            self._release_pod(pod)
            del self.pods[pod.name]

    def scale(self, namespace: str, name: str, replicas: int) -> None:
        key = self.key(namespace, name)

        if key not in self.deployments:
            raise NotFoundError("Deployment not found")

        if replicas < 0:
            raise ValidationError("Replica count cannot be negative")

        deployment = self.deployments[key]
        previous = deployment.replicas
        deployment.replicas = replicas

        try:
            self._reconcile(deployment)
        except Exception:
            deployment.replicas = previous
            raise

        self._record(
            "DEPLOYMENT_SCALED",
            key,
            {"old": previous, "new": replicas}
        )

    def rolling_update(
        self,
        namespace: str,
        name: str,
        new_image: str
    ) -> None:
        key = self.key(namespace, name)

        if key not in self.deployments:
            raise NotFoundError("Deployment not found")

        if not new_image or len(new_image) > 512:
            raise ValidationError("Invalid image reference")

        deployment = self.deployments[key]
        old_image = deployment.image
        old_revision = deployment.revision
        old_pods = self.deployment_pods(deployment)

        if deployment.strategy == DeploymentStrategy.RECREATE:
            for pod in old_pods:
                self._release_pod(pod)
                del self.pods[pod.name]

            deployment.image = new_image
            deployment.revision += 1

            try:
                self._reconcile(deployment)
            except Exception:
                for pod in self.deployment_pods(deployment):
                    self._release_pod(pod)
                    del self.pods[pod.name]

                deployment.image = old_image
                deployment.revision = old_revision
                self._reconcile(deployment)
                raise

        else:
            replacement: list[Pod] = []
            try:
                for _ in range(deployment.replicas):
                    replacement.append(
                        self._create_replacement(deployment, new_image)
                    )
            except Exception:
                for pod in replacement:
                    self._release_pod(pod)
                    self.pods.pop(pod.name, None)
                raise

            deployment.history.append(old_image)
            deployment.image = new_image
            deployment.revision += 1

            for pod in old_pods:
                self._release_pod(pod)
                self.pods.pop(pod.name, None)

            # Replacement pods become the desired revision.
            for pod in replacement:
                pod.revision = deployment.revision

        self._record(
            "ROLLING_UPDATE",
            key,
            {"old_image": old_image, "new_image": new_image}
        )

    def _create_replacement(
        self,
        deployment: Deployment,
        image: str
    ) -> Pod:
        original = deployment.image
        deployment.image = image

        try:
            return self._create_pod(deployment)
        finally:
            deployment.image = original

    def rollback(self, namespace: str, name: str) -> None:
        key = self.key(namespace, name)

        if key not in self.deployments:
            raise NotFoundError("Deployment not found")

        deployment = self.deployments[key]

        if not deployment.history:
            raise ValidationError("No previous revision is available")

        previous_image = deployment.history[-1]
        self.rolling_update(namespace, name, previous_image)
        deployment.history.pop()

        self._record("ROLLBACK", key, {"image": previous_image})

    def create_service(self, service: Service) -> None:
        service.validate()
        key = self.key(service.namespace, service.name)

        if key in self.services:
            raise ValidationError("Service already exists")

        self.services[key] = service
        self._record("SERVICE_CREATED", key, {})

    def service_endpoints(self, namespace: str, name: str) -> list[str]:
        key = self.key(namespace, name)

        if key not in self.services:
            raise NotFoundError("Service not found")

        service = self.services[key]

        return sorted(
            pod.name for pod in self.pods.values()
            if pod.namespace == service.namespace
            and pod.ready
            and all(
                pod.labels.get(label) == value
                for label, value in service.selector.items()
            )
        )

    def simulate_pod_failure(self, pod_name: str) -> None:
        if pod_name not in self.pods:
            raise NotFoundError("Pod not found")

        pod = self.pods[pod_name]
        self._release_pod(pod)
        pod.phase = PodPhase.FAILED
        pod.container.state = ContainerState.TERMINATED
        pod.container.ready = False

        self._record("POD_FAILED", pod_name, {})

        if pod.owner_deployment:
            deployment = self.deployments.get(pod.owner_deployment)

            if deployment:
                self.pods.pop(pod_name, None)
                self._reconcile(deployment)

    def horizontal_scale(
        self,
        namespace: str,
        name: str,
        observed_cpu_percent: float,
        target_cpu_percent: float,
        min_replicas: int,
        max_replicas: int
    ) -> int:
        if not math.isfinite(observed_cpu_percent):
            raise ValidationError("CPU utilization must be finite")

        if target_cpu_percent <= 0:
            raise ValidationError("Target utilization must be positive")

        if min_replicas < 0 or max_replicas < min_replicas:
            raise ValidationError("Invalid autoscaling bounds")

        key = self.key(namespace, name)

        if key not in self.deployments:
            raise NotFoundError("Deployment not found")

        deployment = self.deployments[key]

        desired = math.ceil(
            deployment.replicas
            * observed_cpu_percent
            / target_cpu_percent
        )

        desired = max(min_replicas, min(max_replicas, desired))

        self.scale(namespace, name, desired)
        return desired

    def status(self) -> dict:
        deployment_status = {}

        for key, deployment in self.deployments.items():
            pods = self.deployment_pods(deployment)
            ready = sum(pod.ready for pod in pods)

            deployment_status[key] = {
                "desired": deployment.replicas,
                "current": len(pods),
                "ready": ready,
                "available": ready >= deployment.replicas,
                "image": deployment.image,
                "revision": deployment.revision
            }

        return {
            "cluster": self.name,
            "nodes": len(self.nodes),
            "pods": len(self.pods),
            "running_pods": sum(
                pod.phase == PodPhase.RUNNING
                for pod in self.pods.values()
            ),
            "deployments": deployment_status,
            "services": {
                key: self.service_endpoints(
                    service.namespace, service.name
                )
                for key, service in self.services.items()
            }
        }

    def validate_cluster(self) -> None:
        for pod in self.pods.values():
            if pod.phase == PodPhase.RUNNING and not pod.node_name:
                raise KubernetesError(
                    f"Running pod {pod.name} has no assigned node"
                )

        for node in self.nodes.values():
            if node.allocated_cpu > node.cpu_capacity + 1e-9:
                raise ResourceError("Node CPU capacity exceeded")

            if node.allocated_memory > node.memory_capacity:
                raise ResourceError("Node memory capacity exceeded")


def run_demo() -> None:
    cluster = KubernetesCluster("production-cluster")

    cluster.add_node(Node(
        "worker-1", cpu_capacity=8.0, memory_capacity=8192
    ))
    cluster.add_node(Node(
        "worker-2", cpu_capacity=8.0, memory_capacity=8192
    ))

    resources = ResourceRequirements(
        cpu_request=0.5,
        memory_request=256,
        cpu_limit=1.0,
        memory_limit=512
    )

    deployment = Deployment(
        name="web-api",
        namespace="production",
        labels={"app": "web-api", "tier": "backend"},
        selector={"app": "web-api"},
        replicas=3,
        image="registry.example.com/web-api:1.0.0",
        resources=resources,
        max_surge=1,
        max_unavailable=0
    )

    cluster.create_deployment(deployment)

    cluster.create_service(Service(
        name="web-api-service",
        namespace="production",
        selector={"app": "web-api"},
        port=80,
        target_port=8080
    ))

    print("\nINITIAL CLUSTER")
    print(json.dumps(cluster.status(), indent=2))

    print("\nSCALING")
    cluster.scale("production", "web-api", 5)

    print("\nHORIZONTAL AUTOSCALING")
    desired = cluster.horizontal_scale(
        "production",
        "web-api",
        observed_cpu_percent=85,
        target_cpu_percent=60,
        min_replicas=2,
        max_replicas=8
    )
    print("Autoscaler desired replicas:", desired)

    print("\nROLLING UPDATE")
    cluster.rolling_update(
        "production",
        "web-api",
        "registry.example.com/web-api:2.0.0"
    )

    print("\nSERVICE DISCOVERY")
    print(cluster.service_endpoints(
        "production", "web-api-service"
    ))

    print("\nSIMULATED POD FAILURE")
    pod_name = next(iter(cluster.pods))
    cluster.simulate_pod_failure(pod_name)

    cluster.validate_cluster()

    print("\nFINAL STATUS")
    print(json.dumps(cluster.status(), indent=2))

    print("\nEVENT COUNT:", len(cluster.events))

    print("\nEDGE CASE TESTS")
    try:
        cluster.scale("production", "web-api", -1)
    except ValidationError as error:
        print("Negative replica rejection:", error)

    try:
        cluster.create_service(Service(
            "invalid-service",
            "production",
            {},
            80,
            8080
        ))
    except ValidationError as error:
        print("Empty selector rejection:", error)

    print("\nAll cluster integrity checks passed.")


if __name__ == "__main__":
    run_demo()
