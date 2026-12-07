"use strict";

/*
 * Cloud Networking Policy and Event Engine.
 *
 * Features:
 * - VPC and subnet lifecycle management
 * - CIDR validation and address allocation
 * - Route-table policy evaluation
 * - Longest-prefix matching
 * - Internet and NAT gateway validation
 * - Event-driven network changes
 * - Asynchronous health checks
 * - Immutable event records
 * - Network configuration snapshots
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const fs = require("node:fs/promises");
const path = require("node:path");
const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

class NetworkError extends Error {}
class ValidationError extends NetworkError {}
class RoutingError extends NetworkError {}

const GatewayType = Object.freeze({
    INTERNET: "internet",
    NAT: "nat",
    LOCAL: "local",
    PEERING: "peering"
});

const SubnetType = Object.freeze({
    PUBLIC: "public",
    PRIVATE: "private"
});

function validateIdentifier(value, field) {
    if (
        typeof value !== "string" ||
        !/^[a-zA-Z0-9][a-zA-Z0-9_-]{1,63}$/.test(value)
    ) {
        throw new ValidationError(`Invalid ${field}: ${value}`);
    }
}

function parseIPv4(address) {
    const parts = address.split(".");

    if (
        parts.length !== 4 ||
        parts.some(
            part =>
                !/^(0|[1-9]\d{0,2})$/.test(part) ||
                Number(part) > 255
        )
    ) {
        throw new ValidationError(`Invalid IPv4 address: ${address}`);
    }

    return parts.reduce(
        (result, part) => (result << 8n) | BigInt(Number(part)),
        0n
    );
}

function parseCIDR(cidr) {
    if (typeof cidr !== "string" || !cidr.includes("/")) {
        throw new ValidationError(`Invalid CIDR: ${cidr}`);
    }

    const [address, prefixText, ...extra] = cidr.split("/");

    if (extra.length || !/^(0|[1-9]\d*)$/.test(prefixText)) {
        throw new ValidationError(`Invalid CIDR: ${cidr}`);
    }

    const prefix = Number(prefixText);
    const ip = parseIPv4(address);

    if (prefix < 0 || prefix > 32) {
        throw new ValidationError(`Invalid prefix: ${prefix}`);
    }

    const hostBits = 32n - BigInt(prefix);
    const size = 1n << hostBits;
    const network = (ip / size) * size;

    if (network !== ip) {
        throw new ValidationError(
            `CIDR must use a network address: ${cidr}`
        );
    }

    return {
        address,
        prefix,
        network,
        size,
        end: network + size - 1n
    };
}

function overlaps(a, b) {
    return a.network <= b.end && b.network <= a.end;
}

function contains(cidr, address) {
    const network = parseCIDR(cidr);
    const ip = parseIPv4(address);
    return ip >= network.network && ip <= network.end;
}

class RouteTable {
    #routes = new Map();

    constructor(id) {
        validateIdentifier(id, "route table ID");
        this.id = id;
    }

    add(route) {
        const network = parseCIDR(route.destination);

        if (!Object.values(GatewayType).includes(route.targetType)) {
            throw new ValidationError("Unsupported route target type.");
        }

        if (
            route.targetType !== GatewayType.LOCAL &&
            !route.targetId
        ) {
            throw new ValidationError("Gateway target ID is required.");
        }

        if (this.#routes.has(route.destination)) {
            throw new ValidationError("Duplicate route destination.");
        }

        this.#routes.set(
            route.destination,
            Object.freeze({
                ...route,
                network,
                active: route.active !== false
            })
        );
    }

    resolve(address) {
        const ip = parseIPv4(address);

        const candidates = [...this.#routes.values()]
            .filter(route => {
                return route.active &&
                    ip >= route.network.network &&
                    ip <= route.network.end;
            })
            .sort(
                (a, b) =>
                    b.network.prefix - a.network.prefix
            );

        return candidates[0] || null;
    }

    list() {
        return [...this.#routes.values()].map(
            ({ network, ...route }) => ({ ...route })
        );
    }
}

class CloudNetwork extends EventEmitter {
    #subnets = new Map();
    #gateways = new Map();
    #routeTables = new Map();
    #events = [];
    #revision = 0;

    constructor({ id, cidr, region }) {
        super();

        validateIdentifier(id, "VPC ID");

        this.id = id;
        this.cidr = cidr;
        this.region = region;
        this.network = parseCIDR(cidr);

        if (!region || typeof region !== "string") {
            throw new ValidationError("Region is required.");
        }
    }

    #record(type, payload) {
        const event = Object.freeze({
            id: crypto.randomUUID(),
            sequence: ++this.#revision,
            type,
            timestamp: new Date().toISOString(),
            payload: Object.freeze({ ...payload })
        });

        this.#events.push(event);
        this.emit(type, event);
        this.emit("network:event", event);

        return event;
    }

    addRouteTable(id) {
        const table = new RouteTable(id);

        if (this.#routeTables.has(id)) {
            throw new ValidationError("Route table already exists.");
        }

        this.#routeTables.set(id, table);
        this.#record("route-table.created", { id });

        return table;
    }

    addGateway(gateway) {
        validateIdentifier(gateway.id, "gateway ID");

        if (this.#gateways.has(gateway.id)) {
            throw new ValidationError("Gateway already exists.");
        }

        if (
            !Object.values(GatewayType).includes(gateway.type) ||
            gateway.type === GatewayType.LOCAL
        ) {
            throw new ValidationError("Invalid gateway type.");
        }

        if (
            gateway.type === GatewayType.NAT &&
            !gateway.subnetId
        ) {
            throw new ValidationError("NAT gateway requires a subnet.");
        }

        this.#gateways.set(
            gateway.id,
            {
                ...gateway,
                available: gateway.available !== false
            }
        );

        this.#record("gateway.created", {
            id: gateway.id,
            type: gateway.type
        });
    }

    addSubnet(subnet) {
        validateIdentifier(subnet.id, "subnet ID");

        if (this.#subnets.has(subnet.id)) {
            throw new ValidationError("Subnet already exists.");
        }

        const network = parseCIDR(subnet.cidr);

        if (
            network.network < this.network.network ||
            network.end > this.network.end
        ) {
            throw new ValidationError("Subnet outside VPC.");
        }

        if (!Object.values(SubnetType).includes(subnet.type)) {
            throw new ValidationError("Invalid subnet type.");
        }

        if (!this.#routeTables.has(subnet.routeTableId)) {
            throw new ValidationError("Route table does not exist.");
        }

        for (const existing of this.#subnets.values()) {
            if (overlaps(network, existing.network)) {
                throw new ValidationError("Overlapping subnet.");
            }
        }

        const record = {
            ...subnet,
            network,
            instances: new Set()
        };

        this.#subnets.set(subnet.id, record);

        this.#record("subnet.created", {
            id: subnet.id,
            cidr: subnet.cidr,
            type: subnet.type
        });
    }

    allocateInstance(subnetId, instanceId) {
        validateIdentifier(instanceId, "instance ID");

        const subnet = this.#subnets.get(subnetId);

        if (!subnet) {
            throw new ValidationError("Subnet not found.");
        }

        if (subnet.instances.has(instanceId)) {
            throw new ValidationError("Instance already allocated.");
        }

        subnet.instances.add(instanceId);

        this.#record("instance.allocated", {
            subnetId,
            instanceId
        });
    }

    updateGatewayHealth(gatewayId, available) {
        const gateway = this.#gateways.get(gatewayId);

        if (!gateway) {
            throw new ValidationError("Gateway not found.");
        }

        if (typeof available !== "boolean") {
            throw new ValidationError("Health must be boolean.");
        }

        gateway.available = available;

        this.#record("gateway.health-changed", {
            gatewayId,
            available
        });
    }

    evaluate(sourceIP, destinationIP) {
        const subnet = [...this.#subnets.values()].find(
            item => contains(item.cidr, sourceIP)
        );

        if (!subnet) {
            return {
                allowed: false,
                reason: "Source is outside the VPC."
            };
        }

        const table = this.#routeTables.get(subnet.routeTableId);
        const route = table.resolve(destinationIP);

        if (!route) {
            return {
                allowed: false,
                reason: "No matching route."
            };
        }

        if (route.targetType === GatewayType.LOCAL) {
            return {
                allowed: true,
                path: "VPC local route"
            };
        }

        const gateway = this.#gateways.get(route.targetId);

        if (!gateway || !gateway.available) {
            return {
                allowed: false,
                reason: "Gateway missing or unavailable."
            };
        }

        if (route.targetType === GatewayType.INTERNET) {
            if (subnet.type !== SubnetType.PUBLIC) {
                return {
                    allowed: false,
                    reason: "Internet gateway route requires public subnet."
                };
            }

            return {
                allowed: true,
                path: "Internet Gateway",
                gateway: gateway.id
            };
        }

        if (route.targetType === GatewayType.NAT) {
            if (subnet.type !== SubnetType.PRIVATE) {
                return {
                    allowed: false,
                    reason: "NAT route must originate from private subnet."
                };
            }

            const natSubnet = this.#subnets.get(gateway.subnetId);

            if (!natSubnet || natSubnet.type !== SubnetType.PUBLIC) {
                return {
                    allowed: false,
                    reason: "NAT gateway must be in a public subnet."
                };
            }

            const publicTable = this.#routeTables.get(
                natSubnet.routeTableId
            );

            const internetRoute = publicTable.resolve(destinationIP);

            if (
                !internetRoute ||
                internetRoute.targetType !== GatewayType.INTERNET
            ) {
                return {
                    allowed: false,
                    reason: "NAT gateway has no internet route."
                };
            }

            const igw = this.#gateways.get(internetRoute.targetId);

            if (!igw || !igw.available) {
                return {
                    allowed: false,
                    reason: "Internet gateway unavailable."
                };
            }

            return {
                allowed: true,
                path: "Private subnet -> NAT Gateway -> Internet Gateway",
                gateway: gateway.id
            };
        }

        return {
            allowed: false,
            reason: "Unsupported gateway route."
        };
    }

    async healthReport() {
        // Concurrent health inspection without blocking event processing.
        return Promise.all(
            [...this.#gateways.values()].map(async gateway => ({
                gatewayId: gateway.id,
                type: gateway.type,
                healthy: gateway.available
            }))
        );
    }

    snapshot() {
        return {
            revision: this.#revision,
            vpc: {
                id: this.id,
                cidr: this.cidr,
                region: this.region
            },
            subnets: [...this.#subnets.values()].map(
                subnet => ({
                    id: subnet.id,
                    cidr: subnet.cidr,
                    type: subnet.type,
                    routeTableId: subnet.routeTableId,
                    instances: [...subnet.instances]
                })
            ),
            gateways: [...this.#gateways.values()].map(
                gateway => ({ ...gateway })
            ),
            routeTables: [...this.#routeTables.values()].map(
                table => ({
                    id: table.id,
                    routes: table.list()
                })
            ),
            events: [...this.#events]
        };
    }

    async save(filename) {
        const absolute = path.resolve(filename);
        const temporary = `${absolute}.tmp`;

        try {
            await fs.writeFile(
                temporary,
                JSON.stringify(this.snapshot(), null, 2),
                { encoding: "utf8", mode: 0o600 }
            );

            await fs.rename(temporary, absolute);
        } catch (error) {
            await fs.rm(temporary, { force: true }).catch(() => {});
            throw error;
        }
    }
}

async function main() {
    const network = new CloudNetwork({
        id: "vpc-production",
        cidr: "10.0.0.0/16",
        region: "ap-south-1"
    });

    network.on("network:event", event => {
        console.log(
            `[EVENT ${event.sequence}] ${event.type}`
        );
    });

    const publicTable = network.addRouteTable("rt-public");
    publicTable.add({
        destination: "10.0.0.0/16",
        targetType: GatewayType.LOCAL
    });
    publicTable.add({
        destination: "0.0.0.0/0",
        targetType: GatewayType.INTERNET,
        targetId: "igw-01"
    });

    const privateTable = network.addRouteTable("rt-private");
    privateTable.add({
        destination: "10.0.0.0/16",
        targetType: GatewayType.LOCAL
    });
    privateTable.add({
        destination: "0.0.0.0/0",
        targetType: GatewayType.NAT,
        targetId: "nat-01"
    });

    network.addGateway({
        id: "igw-01",
        type: GatewayType.INTERNET
    });

    network.addSubnet({
        id: "subnet-public",
        cidr: "10.0.1.0/24",
        type: SubnetType.PUBLIC,
        routeTableId: "rt-public"
    });

    network.addSubnet({
        id: "subnet-private",
        cidr: "10.0.2.0/24",
        type: SubnetType.PRIVATE,
        routeTableId: "rt-private"
    });

    network.addGateway({
        id: "nat-01",
        type: GatewayType.NAT,
        subnetId: "subnet-public"
    });

    network.allocateInstance("subnet-public", "web-01");
    network.allocateInstance("subnet-private", "app-01");

    const scenarios = [
        ["10.0.1.10", "8.8.8.8"],
        ["10.0.2.10", "8.8.8.8"],
        ["10.0.2.10", "10.0.1.10"],
        ["192.168.1.10", "8.8.8.8"]
    ];

    console.log("\nTraffic policy evaluation:");

    for (const [source, destination] of scenarios) {
        console.log(
            `${source} -> ${destination}`,
            network.evaluate(source, destination)
        );
    }

    console.log("\nGateway health:");
    console.log(await network.healthReport());

    network.updateGatewayHealth("nat-01", false);

    console.log(
        "\nAfter NAT gateway failure:",
        network.evaluate("10.0.2.10", "8.8.8.8")
    );

    try {
        network.addSubnet({
            id: "subnet-overlap",
            cidr: "10.0.1.128/25",
            type: SubnetType.PUBLIC,
            routeTableId: "rt-public"
        });
    } catch (error) {
        if (!(error instanceof ValidationError)) throw error;
        console.log("\nExpected validation failure:", error.message);
    }

    await network.save("cloud-network-state.json");

    console.log("\nNetwork state saved.");
}

main().catch(error => {
    console.error("Network execution failed:", error.message);
    process.exitCode = 1;
});
