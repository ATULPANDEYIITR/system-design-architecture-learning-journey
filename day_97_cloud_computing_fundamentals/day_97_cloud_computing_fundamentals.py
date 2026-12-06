#!/usr/bin/env python3
"""
Cloud Computing Fundamentals: IaaS, PaaS, and SaaS

A self-contained cloud service model simulator covering:
- Infrastructure as a Service (IaaS)
- Platform as a Service (PaaS)
- Software as a Service (SaaS)
- Shared responsibility
- Resource provisioning
- Service availability
- Cost estimation
- Security controls
- Usage monitoring
- Service lifecycle management
- JSON reporting
"""

from __future__ import annotations

import json
import logging
import math
import re
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from enum import Enum
from pathlib import Path
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
logger = logging.getLogger("cloud_simulator")


class CloudModel(Enum):
    IAAS = "IaaS"
    PAAS = "PaaS"
    SAAS = "SaaS"


class ResourceStatus(Enum):
    REQUESTED = "requested"
    PROVISIONING = "provisioning"
    RUNNING = "running"
    STOPPED = "stopped"
    FAILED = "failed"
    TERMINATED = "terminated"


class Responsibility(Enum):
    CUSTOMER = "customer"
    PROVIDER = "provider"
    SHARED = "shared"


class CloudError(Exception):
    """Base exception for cloud operations."""


class ValidationError(CloudError):
    pass


class ProvisioningError(CloudError):
    pass


class ResourceNotFoundError(CloudError):
    pass


@dataclass(frozen=True)
class CloudConfiguration:
    region: str
    availability_zone: str
    provider: str

    def __post_init__(self) -> None:
        if not re.fullmatch(r"[a-z]{2,4}-[a-z]+-\d+", self.region):
            raise ValidationError("Invalid cloud region format.")

        if not self.availability_zone.startswith(self.region):
            raise ValidationError(
                "Availability zone must belong to the selected region."
            )

        if not self.provider.strip():
            raise ValidationError("Provider cannot be empty.")


@dataclass
class CloudResource:
    resource_id: str
    name: str
    model: CloudModel
    configuration: CloudConfiguration
    cpu: int
    memory_gb: int
    storage_gb: int
    monthly_hours: int
    hourly_cpu_rate: float
    hourly_memory_rate: float
    monthly_storage_rate: float
    status: ResourceStatus = ResourceStatus.REQUESTED
    tags: dict[str, str] = field(default_factory=dict)
    created_at: str = field(
        default_factory=lambda: datetime.now(timezone.utc).isoformat()
    )

    def validate(self) -> None:
        if not self.resource_id or not self.name.strip():
            raise ValidationError("Resource ID and name are required.")

        if self.cpu < 1 or self.cpu > 256:
            raise ValidationError("CPU must be between 1 and 256.")

        if self.memory_gb < 1 or self.memory_gb > 4096:
            raise ValidationError("Memory must be between 1 and 4096 GB.")

        if self.storage_gb < 1 or self.storage_gb > 100000:
            raise ValidationError("Storage must be between 1 and 100000 GB.")

        if not 0 <= self.monthly_hours <= 744:
            raise ValidationError("Monthly hours must be between 0 and 744.")

        rates = (
            self.hourly_cpu_rate,
            self.hourly_memory_rate,
            self.monthly_storage_rate,
        )

        if any(not math.isfinite(rate) or rate < 0 for rate in rates):
            raise ValidationError("Rates must be finite and nonnegative.")

        if len(self.tags) > 20:
            raise ValidationError("A resource can have at most 20 tags.")

        if any(
            len(key) > 64 or len(value) > 256
            for key, value in self.tags.items()
        ):
            raise ValidationError("Tag length exceeds permitted limits.")


@dataclass(frozen=True)
class CostBreakdown:
    compute_cost: float
    memory_cost: float
    storage_cost: float
    total_cost: float


class CloudCostCalculator:
    """Calculate estimated monthly cloud expenditure."""

    @staticmethod
    def calculate(resource: CloudResource) -> CostBreakdown:
        resource.validate()

        compute = resource.cpu * resource.hourly_cpu_rate * resource.monthly_hours

        memory = (
            resource.memory_gb
            * resource.hourly_memory_rate
            * resource.monthly_hours
        )

        storage = resource.storage_gb * resource.monthly_storage_rate

        return CostBreakdown(
            compute_cost=round(compute, 2),
            memory_cost=round(memory, 2),
            storage_cost=round(storage, 2),
            total_cost=round(compute + memory + storage, 2),
        )


class ResponsibilityMatrix:
    """
    Illustrative shared-responsibility model.

    Provider and customer obligations differ by service model.
    Actual contractual responsibilities depend on the service.
    """

    MATRIX = {
        CloudModel.IAAS: {
            "physical_datacenter": Responsibility.PROVIDER,
            "physical_network": Responsibility.PROVIDER,
            "virtualization": Responsibility.PROVIDER,
            "operating_system": Responsibility.CUSTOMER,
            "middleware": Responsibility.CUSTOMER,
            "application": Responsibility.CUSTOMER,
            "application_data": Responsibility.CUSTOMER,
            "identity_configuration": Responsibility.CUSTOMER,
        },
        CloudModel.PAAS: {
            "physical_datacenter": Responsibility.PROVIDER,
            "physical_network": Responsibility.PROVIDER,
            "virtualization": Responsibility.PROVIDER,
            "operating_system": Responsibility.PROVIDER,
            "middleware": Responsibility.PROVIDER,
            "application_runtime": Responsibility.PROVIDER,
            "application": Responsibility.CUSTOMER,
            "application_data": Responsibility.CUSTOMER,
            "identity_configuration": Responsibility.SHARED,
        },
        CloudModel.SAAS: {
            "physical_datacenter": Responsibility.PROVIDER,
            "physical_network": Responsibility.PROVIDER,
            "virtualization": Responsibility.PROVIDER,
            "operating_system": Responsibility.PROVIDER,
            "middleware": Responsibility.PROVIDER,
            "application": Responsibility.PROVIDER,
            "application_data": Responsibility.SHARED,
            "identity_configuration": Responsibility.SHARED,
        },
    }

    @classmethod
    def get_matrix(cls, model: CloudModel) -> dict[str, str]:
        return {
            component: responsibility.value
            for component, responsibility in cls.MATRIX[model].items()
        }


class CloudProvider:
    """In-memory resource lifecycle and provisioning engine."""

    def __init__(
        self,
        configuration: CloudConfiguration,
        monthly_budget: float = 10000.0,
    ) -> None:
        if not math.isfinite(monthly_budget) or monthly_budget < 0:
            raise ValidationError("Invalid monthly budget.")

        self.configuration = configuration
        self.monthly_budget = monthly_budget
        self.resources: dict[str, CloudResource] = {}

    def provision(self, resource: CloudResource) -> CloudResource:
        resource.validate()

        if resource.resource_id in self.resources:
            raise ValidationError("Resource ID already exists.")

        if resource.configuration != self.configuration:
            raise ValidationError("Resource configuration mismatch.")

        estimate = CloudCostCalculator.calculate(resource)

        current_cost = sum(
            CloudCostCalculator.calculate(item).total_cost
            for item in self.resources.values()
            if item.status not in (
                ResourceStatus.TERMINATED,
                ResourceStatus.FAILED,
            )
        )

        if current_cost + estimate.total_cost > self.monthly_budget:
            raise ProvisioningError("Monthly budget exceeded.")

        try:
            resource.status = ResourceStatus.PROVISIONING
            self.resources[resource.resource_id] = resource

            # The simulator completes provisioning synchronously.
            resource.status = ResourceStatus.RUNNING

            logger.info("Provisioned resource %s", resource.resource_id)
            return resource

        except Exception:
            self.resources.pop(resource.resource_id, None)
            resource.status = ResourceStatus.FAILED
            raise

    def get_resource(self, resource_id: str) -> CloudResource:
        try:
            return self.resources[resource_id]
        except KeyError as exc:
            raise ResourceNotFoundError(resource_id) from exc

    def stop(self, resource_id: str) -> None:
        resource = self.get_resource(resource_id)

        if resource.status != ResourceStatus.RUNNING:
            raise CloudError("Only running resources can be stopped.")

        resource.status = ResourceStatus.STOPPED

    def start(self, resource_id: str) -> None:
        resource = self.get_resource(resource_id)

        if resource.status != ResourceStatus.STOPPED:
            raise CloudError("Only stopped resources can be started.")

        resource.status = ResourceStatus.RUNNING

    def terminate(self, resource_id: str) -> None:
        resource = self.get_resource(resource_id)

        if resource.status == ResourceStatus.TERMINATED:
            raise CloudError("Resource is already terminated.")

        resource.status = ResourceStatus.TERMINATED

    def estimate_all(self) -> float:
        return round(
            sum(
                CloudCostCalculator.calculate(resource).total_cost
                for resource in self.resources.values()
                if resource.status not in (
                    ResourceStatus.TERMINATED,
                    ResourceStatus.FAILED,
                )
            ),
            2,
        )

    def inventory(self) -> list[dict[str, Any]]:
        return [
            {
                **asdict(resource),
                "model": resource.model.value,
                "status": resource.status.value,
                "configuration": asdict(resource.configuration),
                "cost": asdict(
                    CloudCostCalculator.calculate(resource)
                ),
            }
            for resource in self.resources.values()
        ]


class CloudServiceCatalog:
    """Compare the three cloud delivery models."""

    SERVICES = {
        CloudModel.IAAS: {
            "service": "Virtual machines, networks and storage",
            "customer_control": "High",
            "typical_user": "Infrastructure administrator",
            "examples": ["Virtual machines", "Virtual networks"],
        },
        CloudModel.PAAS: {
            "service": "Managed application development platform",
            "customer_control": "Medium",
            "typical_user": "Application developer",
            "examples": ["Managed application runtime", "Managed database"],
        },
        CloudModel.SAAS: {
            "service": "Ready-to-use software applications",
            "customer_control": "Low",
            "typical_user": "Business application user",
            "examples": ["Email software", "CRM software"],
        },
    }

    @classmethod
    def describe(cls, model: CloudModel) -> dict[str, Any]:
        return cls.SERVICES[model].copy()


def build_demo_resource(
    resource_id: str,
    name: str,
    model: CloudModel,
    configuration: CloudConfiguration,
    cpu: int,
    memory: int,
    storage: int,
) -> CloudResource:
    rates = {
        CloudModel.IAAS: (0.045, 0.006, 0.12),
        CloudModel.PAAS: (0.060, 0.008, 0.15),
        CloudModel.SAAS: (0.030, 0.004, 0.10),
    }

    cpu_rate, memory_rate, storage_rate = rates[model]

    return CloudResource(
        resource_id=resource_id,
        name=name,
        model=model,
        configuration=configuration,
        cpu=cpu,
        memory_gb=memory,
        storage_gb=storage,
        monthly_hours=200,
        hourly_cpu_rate=cpu_rate,
        hourly_memory_rate=memory_rate,
        monthly_storage_rate=storage_rate,
        tags={"environment": "development", "owner": "engineering"},
    )


def run_tests() -> None:
    configuration = CloudConfiguration(
        provider="ExampleCloud",
        region="ap-south-1",
        availability_zone="ap-south-1a",
    )

    resource = build_demo_resource(
        "vm-test",
        "Test Virtual Machine",
        CloudModel.IAAS,
        configuration,
        2,
        8,
        100,
    )

    cost = CloudCostCalculator.calculate(resource)
    assert cost.total_cost > 0

    assert (
        ResponsibilityMatrix.get_matrix(CloudModel.IAAS)["operating_system"]
        == "customer"
    )

    provider = CloudProvider(configuration, 10000)
    provider.provision(resource)

    assert resource.status == ResourceStatus.RUNNING

    provider.stop("vm-test")
    assert resource.status == ResourceStatus.STOPPED

    provider.start("vm-test")
    assert resource.status == ResourceStatus.RUNNING

    provider.terminate("vm-test")
    assert resource.status == ResourceStatus.TERMINATED

    try:
        CloudConfiguration("bad", "bad-zone", "Provider")
        raise AssertionError("Invalid region should fail.")
    except ValidationError:
        pass

    try:
        CloudCostCalculator.calculate(
            build_demo_resource(
                "bad-vm",
                "Invalid VM",
                CloudModel.IAAS,
                configuration,
                0,
                8,
                100,
            )
        )
        raise AssertionError("Invalid CPU should fail.")
    except ValidationError:
        pass

    print("All tests passed.")


def main() -> None:
    configuration = CloudConfiguration(
        provider="ExampleCloud",
        region="ap-south-1",
        availability_zone="ap-south-1a",
    )

    provider = CloudProvider(
        configuration=configuration,
        monthly_budget=10000,
    )

    resources = [
        build_demo_resource(
            "vm-001",
            "Production Web Server",
            CloudModel.IAAS,
            configuration,
            4,
            16,
            200,
        ),
        build_demo_resource(
            "platform-001",
            "Application Runtime",
            CloudModel.PAAS,
            configuration,
            2,
            8,
            100,
        ),
        build_demo_resource(
            "software-001",
            "Business Software Subscription",
            CloudModel.SAAS,
            configuration,
            1,
            4,
            50,
        ),
    ]

    for resource in resources:
        provider.provision(resource)

    print("\nCLOUD SERVICE MODEL COMPARISON")

    for model in CloudModel:
        print(
            model.value,
            json.dumps(CloudServiceCatalog.describe(model), indent=2),
        )

    print("\nSHARED RESPONSIBILITY")

    for model in CloudModel:
        print(
            model.value,
            json.dumps(ResponsibilityMatrix.get_matrix(model), indent=2),
        )

    print("\nRESOURCE INVENTORY")

    print(json.dumps(provider.inventory(), indent=2))

    print("\nTOTAL ESTIMATED MONTHLY COST")

    print(f"${provider.estimate_all():,.2f}")

    report = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "provider": configuration.provider,
        "region": configuration.region,
        "monthly_budget": provider.monthly_budget,
        "estimated_monthly_cost": provider.estimate_all(),
        "resources": provider.inventory(),
    }

    output = Path("cloud_computing_report.json")

    output.write_text(
        json.dumps(report, indent=2),
        encoding="utf-8",
    )

    print(f"\nReport saved to {output.resolve()}")

    run_tests()


if __name__ == "__main__":
    main()
