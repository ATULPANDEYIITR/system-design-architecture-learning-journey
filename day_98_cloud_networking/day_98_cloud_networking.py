#!/usr/bin/env python3
"""
Cloud Networking: VPC, Subnets, Routing Tables, and Gateways.

A self-contained cloud-networking simulator covering:
- VPC address spaces and CIDR validation
- Public and private subnet allocation
- Route tables and longest-prefix matching
- Internet gateways and NAT gateways
- Public and private traffic paths
- Network segmentation and reachability
- Route validation and failure handling
- JSON configuration export and import
- Unit-style assertions

Runtime: Python 3.10+
Dependencies: Python standard library only.
"""

from __future__ import annotations

import argparse
import ipaddress
import json
import logging
from dataclasses import asdict, dataclass, field
from enum import Enum
from pathlib import Path
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("cloud-networking")


class NetworkError(Exception):
    """Base exception for network configuration errors."""


class ValidationError(NetworkError):
    """Raised when network configuration is invalid."""


class RouteError(NetworkError):
    """Raised when a route cannot be resolved."""


class GatewayType(Enum):
    INTERNET = "internet"
    NAT = "nat"
    LOCAL = "local"
    PEERING = "peering"


class SubnetType(Enum):
    PUBLIC = "public"
    PRIVATE = "private"


@dataclass
class Gateway:
    gateway_id: str
    gateway_type: GatewayType
    available: bool = True
    public_ip: Optional[str] = None
    subnet_id: Optional[str] = None

    def __post_init__(self):
        if not self.gateway_id.strip():
            raise ValidationError("Gateway ID cannot be empty.")

        if self.public_ip:
            try:
                ip = ipaddress.ip_address(self.public_ip)
            except ValueError as exc:
                raise ValidationError("Invalid gateway IP.") from exc

            if not ip.is_global:
                raise ValidationError(
                    "Gateway public IP must be globally routable."
                )


@dataclass
class Route:
    destination: str
    target_type: GatewayType
    target_id: Optional[str] = None
    active: bool = True

    def __post_init__(self):
        try:
            self.network = ipaddress.ip_network(
                self.destination,
                strict=True
            )
        except ValueError as exc:
            raise ValidationError(
                f"Invalid route CIDR: {self.destination}"
            ) from exc

        if self.target_type == GatewayType.LOCAL and self.target_id:
            raise ValidationError("Local routes cannot reference gateways.")

        if self.target_type != GatewayType.LOCAL and not self.target_id:
            raise ValidationError("Gateway routes require a target ID.")


@dataclass
class RouteTable:
    table_id: str
    routes: list[Route] = field(default_factory=list)

    def add_route(self, route: Route):
        for existing in self.routes:
            if existing.destination == route.destination:
                raise ValidationError(
                    f"Duplicate route: {route.destination}"
                )
        self.routes.append(route)

    def resolve(self, destination: str) -> Optional[Route]:
        """Apply longest-prefix matching."""

        try:
            address = ipaddress.ip_address(destination)
        except ValueError as exc:
            raise ValidationError("Invalid destination IP.") from exc

        candidates = [
            route for route in self.routes
            if route.active and address.version == route.network.version
            and address in route.network
        ]

        if not candidates:
            return None

        return max(
            candidates,
            key=lambda route: route.network.prefixlen
        )


@dataclass
class Subnet:
    subnet_id: str
    cidr: str
    subnet_type: SubnetType
    availability_zone: str
    route_table_id: str
    instances: set[str] = field(default_factory=set)

    def __post_init__(self):
        try:
            self.network = ipaddress.ip_network(self.cidr, strict=True)
        except ValueError as exc:
            raise ValidationError(
                f"Invalid subnet CIDR: {self.cidr}"
            ) from exc

        if not self.availability_zone.strip():
            raise ValidationError("Availability zone is required.")

    def allocate_instance(self, instance_id: str):
        if not instance_id.strip():
            raise ValidationError("Instance ID cannot be empty.")

        if instance_id in self.instances:
            raise ValidationError("Instance already exists.")

        self.instances.add(instance_id)


@dataclass
class VPC:
    vpc_id: str
    cidr: str
    region: str
    subnets: dict[str, Subnet] = field(default_factory=dict)
    gateways: dict[str, Gateway] = field(default_factory=dict)
    route_tables: dict[str, RouteTable] = field(default_factory=dict)

    def __post_init__(self):
        try:
            self.network = ipaddress.ip_network(self.cidr, strict=True)
        except ValueError as exc:
            raise ValidationError("Invalid VPC CIDR.") from exc

        if not self.region.strip():
            raise ValidationError("Region is required.")

    def add_route_table(self, table: RouteTable):
        if table.table_id in self.route_tables:
            raise ValidationError("Route table already exists.")

        self.route_tables[table.table_id] = table

    def add_gateway(self, gateway: Gateway):
        if gateway.gateway_id in self.gateways:
            raise ValidationError("Gateway already exists.")

        self.gateways[gateway.gateway_id] = gateway

    def add_subnet(self, subnet: Subnet):
        if subnet.subnet_id in self.subnets:
            raise ValidationError("Subnet already exists.")

        if subnet.network.version != self.network.version:
            raise ValidationError("Subnet IP version differs from VPC.")

        if not subnet.network.subnet_of(self.network):
            raise ValidationError("Subnet must belong to the VPC CIDR.")

        if subnet.route_table_id not in self.route_tables:
            raise ValidationError("Route table does not exist.")

        for existing in self.subnets.values():
            if subnet.network.overlaps(existing.network):
                raise ValidationError("Subnet CIDRs cannot overlap.")

        self.subnets[subnet.subnet_id] = subnet

    def validate_routes(self):
        errors = []

        for table in self.route_tables.values():
            for route in table.routes:
                if route.target_type == GatewayType.LOCAL:
                    if not route.network.subnet_of(self.network):
                        errors.append(
                            f"{table.table_id}: invalid local route"
                        )
                else:
                    gateway = self.gateways.get(route.target_id)

                    if gateway is None:
                        errors.append(
                            f"{table.table_id}: missing gateway "
                            f"{route.target_id}"
                        )
                    elif not gateway.available:
                        errors.append(
                            f"{table.table_id}: unavailable gateway "
                            f"{route.target_id}"
                        )

        return errors

    def find_subnet(self, address: str) -> Optional[Subnet]:
        ip = ipaddress.ip_address(address)

        for subnet in self.subnets.values():
            if ip.version == subnet.network.version:
                if ip in subnet.network:
                    return subnet

        return None

    def evaluate_traffic(self, source_ip: str, destination_ip: str):
        """Evaluate outbound traffic using the source subnet's route table."""

        source = ipaddress.ip_address(source_ip)
        destination = ipaddress.ip_address(destination_ip)

        if source.version != destination.version:
            return {"allowed": False, "reason": "IP version mismatch"}

        subnet = self.find_subnet(source_ip)

        if subnet is None:
            return {"allowed": False, "reason": "Source outside VPC"}

        table = self.route_tables[subnet.route_table_id]
        route = table.resolve(destination_ip)

        if route is None:
            return {"allowed": False, "reason": "No matching route"}

        if route.target_type == GatewayType.LOCAL:
            return {
                "allowed": True,
                "path": "VPC local routing",
                "route": route.destination
            }

        gateway = self.gateways.get(route.target_id)

        if gateway is None or not gateway.available:
            return {
                "allowed": False,
                "reason": "Gateway unavailable"
            }

        if route.target_type == GatewayType.INTERNET:
            if subnet.subnet_type != SubnetType.PUBLIC:
                return {
                    "allowed": False,
                    "reason": "Internet gateway route on non-public subnet"
                }

            return {
                "allowed": True,
                "path": "Internet Gateway",
                "gateway": gateway.gateway_id,
                "route": route.destination
            }

        if route.target_type == GatewayType.NAT:
            if subnet.subnet_type != SubnetType.PRIVATE:
                return {
                    "allowed": False,
                    "reason": "NAT gateway route expected from private subnet"
                }

            nat_subnet = self.subnets.get(gateway.subnet_id)

            if nat_subnet is None:
                return {
                    "allowed": False,
                    "reason": "NAT gateway subnet does not exist"
                }

            if nat_subnet.subnet_type != SubnetType.PUBLIC:
                return {
                    "allowed": False,
                    "reason": "NAT gateway must reside in a public subnet"
                }

            nat_table = self.route_tables[nat_subnet.route_table_id]
            internet_route = nat_table.resolve(destination_ip)

            if (
                internet_route is None
                or internet_route.target_type != GatewayType.INTERNET
                or not self.gateways.get(
                    internet_route.target_id,
                    Gateway("", GatewayType.INTERNET, False)
                ).available
            ):
                return {
                    "allowed": False,
                    "reason": "NAT gateway has no working internet path"
                }

            return {
                "allowed": True,
                "path": "Private subnet -> NAT Gateway -> Internet Gateway",
                "gateway": gateway.gateway_id,
                "route": route.destination
            }

        return {
            "allowed": False,
            "reason": f"Unsupported gateway type: {route.target_type.value}"
        }

    def export_configuration(self, destination: Path):
        """Export a sanitized, JSON-serializable configuration."""

        data = {
            "vpc": {
                "id": self.vpc_id,
                "cidr": self.cidr,
                "region": self.region
            },
            "subnets": [
                {
                    "id": s.subnet_id,
                    "cidr": s.cidr,
                    "type": s.subnet_type.value,
                    "availability_zone": s.availability_zone,
                    "route_table": s.route_table_id,
                    "instances": sorted(s.instances)
                }
                for s in self.subnets.values()
            ],
            "gateways": [
                {
                    "id": g.gateway_id,
                    "type": g.gateway_type.value,
                    "available": g.available,
                    "public_ip": g.public_ip,
                    "subnet_id": g.subnet_id
                }
                for g in self.gateways.values()
            ],
            "route_tables": [
                {
                    "id": table.table_id,
                    "routes": [
                        {
                            "destination": r.destination,
                            "target_type": r.target_type.value,
                            "target_id": r.target_id,
                            "active": r.active
                        }
                        for r in table.routes
                    ]
                }
                for table in self.route_tables.values()
            ]
        }

        destination = destination.resolve()
        destination.parent.mkdir(parents=True, exist_ok=True)

        temporary = destination.with_suffix(destination.suffix + ".tmp")

        try:
            temporary.write_text(
                json.dumps(data, indent=2),
                encoding="utf-8"
            )
            temporary.replace(destination)
        except OSError:
            temporary.unlink(missing_ok=True)
            raise


def build_demo_vpc() -> VPC:
    vpc = VPC(
        vpc_id="vpc-production",
        cidr="10.0.0.0/16",
        region="ap-south-1"
    )

    public_table = RouteTable("rt-public")
    private_table = RouteTable("rt-private")

    public_table.add_route(
        Route("10.0.0.0/16", GatewayType.LOCAL)
    )
    public_table.add_route(
        Route("0.0.0.0/0", GatewayType.INTERNET, "igw-production")
    )

    private_table.add_route(
        Route("10.0.0.0/16", GatewayType.LOCAL)
    )
    private_table.add_route(
        Route("0.0.0.0/0", GatewayType.NAT, "nat-production")
    )

    vpc.add_route_table(public_table)
    vpc.add_route_table(private_table)

    vpc.add_gateway(
        Gateway(
            "igw-production",
            GatewayType.INTERNET,
            public_ip="8.8.8.8"
        )
    )

    vpc.add_gateway(
        Gateway(
            "nat-production",
            GatewayType.NAT,
            public_ip="1.1.1.1",
            subnet_id="subnet-public-a"
        )
    )

    public_subnet = Subnet(
        "subnet-public-a",
        "10.0.1.0/24",
        SubnetType.PUBLIC,
        "ap-south-1a",
        "rt-public"
    )

    private_subnet = Subnet(
        "subnet-private-a",
        "10.0.2.0/24",
        SubnetType.PRIVATE,
        "ap-south-1a",
        "rt-private"
    )

    public_subnet.allocate_instance("web-01")
    private_subnet.allocate_instance("app-01")

    vpc.add_subnet(public_subnet)
    vpc.add_subnet(private_subnet)

    return vpc


def run_tests(vpc: VPC):
    assert not vpc.validate_routes()

    assert vpc.evaluate_traffic(
        "10.0.1.10", "8.8.8.8"
    )["allowed"]

    assert vpc.evaluate_traffic(
        "10.0.2.10", "8.8.8.8"
    )["allowed"]

    assert vpc.evaluate_traffic(
        "10.0.2.10", "10.0.1.10"
    )["allowed"]

    assert not vpc.evaluate_traffic(
        "192.168.1.10", "8.8.8.8"
    )["allowed"]

    # Longest-prefix matching must prefer /24 over /16.
    table = RouteTable("rt-test")
    table.add_route(Route("10.0.0.0/16", GatewayType.LOCAL))
    table.add_route(
        Route("10.0.2.0/24", GatewayType.PEERING, "peer-01")
    )

    assert table.resolve("10.0.2.10").target_id == "peer-01"

    try:
        vpc.add_subnet(
            Subnet(
                "subnet-overlap",
                "10.0.1.128/25",
                SubnetType.PUBLIC,
                "ap-south-1b",
                "rt-public"
            )
        )
    except ValidationError:
        pass
    else:
        raise AssertionError("Overlapping subnet was accepted.")

    print("All networking tests passed.")


def main():
    parser = argparse.ArgumentParser(
        description="VPC networking and routing simulator."
    )
    parser.add_argument(
        "--export",
        type=Path,
        default=Path("vpc-network.json")
    )
    args = parser.parse_args()

    try:
        vpc = build_demo_vpc()

        print(f"\nVPC: {vpc.vpc_id}")
        print(f"CIDR: {vpc.cidr}")
        print(f"Region: {vpc.region}")

        print("\nTraffic evaluation:")

        scenarios = [
            ("10.0.1.10", "8.8.8.8"),
            ("10.0.2.10", "8.8.8.8"),
            ("10.0.2.10", "10.0.1.10"),
            ("10.0.2.10", "203.0.113.10")
        ]

        for source, destination in scenarios:
            result = vpc.evaluate_traffic(source, destination)
            print(f"{source} -> {destination}: {result}")

        print("\nRoute validation:", vpc.validate_routes())

        run_tests(vpc)

        vpc.export_configuration(args.export)
        print(f"Configuration exported to {args.export}")

    except (NetworkError, OSError) as exc:
        logger.error("Execution failed: %s", exc)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
