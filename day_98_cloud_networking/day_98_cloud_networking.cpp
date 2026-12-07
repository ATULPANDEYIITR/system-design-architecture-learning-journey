#include <algorithm>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

/*
 * Cloud Networking Governance and Routing Engine.
 *
 * C++17 implementation:
 * - IPv4 CIDR parsing
 * - VPC and subnet validation
 * - Gateway lifecycle
 * - Longest-prefix routing
 * - Public/private traffic classification
 * - NAT gateway path validation
 * - Route eligibility evaluation
 * - Protected network configuration
 * - Failure reporting
 */

class NetworkError : public runtime_error {
public:
    explicit NetworkError(const string& message)
        : runtime_error(message) {}
};

class IPv4 {
public:
    static uint32_t parse(const string& address) {
        stringstream input(address);
        string part;
        uint32_t result = 0;

        for (int i = 0; i < 4; ++i) {
            if (!getline(input, part, '.')) {
                throw NetworkError("Invalid IPv4 address: " + address);
            }

            if (part.empty() || part.size() > 3) {
                throw NetworkError("Invalid IPv4 octet.");
            }

            for (char c : part) {
                if (!isdigit(static_cast<unsigned char>(c))) {
                    throw NetworkError("Invalid IPv4 character.");
                }
            }

            int value = stoi(part);

            if (value > 255) {
                throw NetworkError("IPv4 octet exceeds 255.");
            }

            result = (result << 8) | static_cast<uint32_t>(value);
        }

        if (getline(input, part, '.')) {
            throw NetworkError("Too many IPv4 octets.");
        }

        return result;
    }

    static string format(uint32_t address) {
        ostringstream output;

        output
            << ((address >> 24) & 255) << "."
            << ((address >> 16) & 255) << "."
            << ((address >> 8) & 255) << "."
            << (address & 255);

        return output.str();
    }
};

struct CIDR {
    uint32_t network;
    uint32_t last;
    int prefix;

    static CIDR parse(const string& value) {
        size_t separator = value.find('/');

        if (separator == string::npos) {
            throw NetworkError("CIDR prefix is missing.");
        }

        uint32_t address = IPv4::parse(
            value.substr(0, separator)
        );

        string prefixText = value.substr(separator + 1);

        if (prefixText.empty()) {
            throw NetworkError("Empty CIDR prefix.");
        }

        for (char c : prefixText) {
            if (!isdigit(static_cast<unsigned char>(c))) {
                throw NetworkError("Invalid CIDR prefix.");
            }
        }

        int prefix = stoi(prefixText);

        if (prefix < 0 || prefix > 32) {
            throw NetworkError("CIDR prefix must be 0-32.");
        }

        uint32_t mask = prefix == 0
            ? 0
            : static_cast<uint32_t>(
                0xFFFFFFFFULL << (32 - prefix)
            );

        uint32_t network = address & mask;

        if (network != address) {
            throw NetworkError(
                "CIDR must identify a network address: " + value
            );
        }

        uint32_t last = network | ~mask;

        return {network, last, prefix};
    }

    bool contains(uint32_t address) const {
        return address >= network && address <= last;
    }

    bool contains(const CIDR& other) const {
        return other.network >= network && other.last <= last;
    }

    bool overlaps(const CIDR& other) const {
        return network <= other.last && other.network <= last;
    }
};

enum class GatewayType {
    Internet,
    NAT,
    Local,
    Peering
};

enum class SubnetType {
    Public,
    Private
};

struct Gateway {
    string id;
    GatewayType type;
    bool available;
    string subnetId;
};

struct Route {
    CIDR destination;
    GatewayType targetType;
    string targetId;
    bool active;
};

class RouteTable {
private:
    string id;
    vector<Route> routes;

public:
    explicit RouteTable(string identifier)
        : id(move(identifier)) {
        if (id.empty()) {
            throw NetworkError("Route table ID is required.");
        }
    }

    const string& getId() const {
        return id;
    }

    void addRoute(
        const string& destination,
        GatewayType type,
        const string& targetId = "",
        bool active = true
    ) {
        CIDR network = CIDR::parse(destination);

        if (type != GatewayType::Local && targetId.empty()) {
            throw NetworkError("Gateway target is required.");
        }

        for (const auto& route : routes) {
            if (
                route.destination.network == network.network &&
                route.destination.prefix == network.prefix
            ) {
                throw NetworkError("Duplicate route.");
            }
        }

        routes.push_back({
            network,
            type,
            targetId,
            active
        });
    }

    optional<Route> resolve(uint32_t destination) const {
        const Route* best = nullptr;

        for (const auto& route : routes) {
            if (
                !route.active ||
                !route.destination.contains(destination)
            ) {
                continue;
            }

            if (
                best == nullptr ||
                route.destination.prefix >
                    best->destination.prefix
            ) {
                best = &route;
            }
        }

        if (best == nullptr) {
            return nullopt;
        }

        return *best;
    }
};

struct Subnet {
    string id;
    CIDR network;
    SubnetType type;
    string availabilityZone;
    string routeTableId;
    set<string> instances;
};

struct TrafficResult {
    bool allowed;
    string reason;
    string path;
};

class VPC {
private:
    string id;
    CIDR network;
    string region;

    map<string, Subnet> subnets;
    map<string, Gateway> gateways;
    map<string, RouteTable> routeTables;

    const Subnet* findSubnet(uint32_t address) const {
        for (const auto& [key, subnet] : subnets) {
            if (subnet.network.contains(address)) {
                return &subnet;
            }
        }

        return nullptr;
    }

    TrafficResult reject(const string& reason) const {
        return {false, reason, ""};
    }

public:
    VPC(string identifier, string cidr, string cloudRegion)
        : id(move(identifier)),
          network(CIDR::parse(cidr)),
          region(move(cloudRegion)) {

        if (id.empty() || region.empty()) {
            throw NetworkError("VPC ID and region are required.");
        }
    }

    void addRouteTable(const string& tableId) {
        if (routeTables.count(tableId)) {
            throw NetworkError("Route table already exists.");
        }

        routeTables.emplace(
            piecewise_construct,
            forward_as_tuple(tableId),
            forward_as_tuple(tableId)
        );
    }

    RouteTable& getRouteTable(const string& tableId) {
        auto iterator = routeTables.find(tableId);

        if (iterator == routeTables.end()) {
            throw NetworkError("Route table not found.");
        }

        return iterator->second;
    }

    void addGateway(const Gateway& gateway) {
        if (gateway.id.empty()) {
            throw NetworkError("Gateway ID is required.");
        }

        if (gateway.type == GatewayType::Local) {
            throw NetworkError("Local routing is not a gateway.");
        }

        if (gateways.count(gateway.id)) {
            throw NetworkError("Gateway already exists.");
        }

        gateways.emplace(gateway.id, gateway);
    }

    void addSubnet(
        const string& subnetId,
        const string& cidr,
        SubnetType type,
        const string& zone,
        const string& routeTableId
    ) {
        if (subnetId.empty() || zone.empty()) {
            throw NetworkError("Subnet ID and zone are required.");
        }

        if (subnets.count(subnetId)) {
            throw NetworkError("Subnet already exists.");
        }

        CIDR candidate = CIDR::parse(cidr);

        if (!network.contains(candidate)) {
            throw NetworkError("Subnet is outside VPC.");
        }

        if (!routeTables.count(routeTableId)) {
            throw NetworkError("Route table does not exist.");
        }

        for (const auto& [key, existing] : subnets) {
            if (candidate.overlaps(existing.network)) {
                throw NetworkError("Overlapping subnet CIDRs.");
            }
        }

        subnets.emplace(
            subnetId,
            Subnet{
                subnetId,
                candidate,
                type,
                zone,
                routeTableId,
                {}
            }
        );
    }

    void allocateInstance(
        const string& subnetId,
        const string& instanceId
    ) {
        auto iterator = subnets.find(subnetId);

        if (iterator == subnets.end()) {
            throw NetworkError("Subnet does not exist.");
        }

        if (instanceId.empty()) {
            throw NetworkError("Instance ID is required.");
        }

        if (!iterator->second.instances.insert(instanceId).second) {
            throw NetworkError("Instance already allocated.");
        }
    }

    TrafficResult evaluate(
        const string& sourceIP,
        const string& destinationIP
    ) const {
        uint32_t source = IPv4::parse(sourceIP);
        uint32_t destination = IPv4::parse(destinationIP);

        const Subnet* subnet = findSubnet(source);

        if (!subnet) {
            return reject("Source is outside VPC.");
        }

        const RouteTable& table =
            routeTables.at(subnet->routeTableId);

        optional<Route> route = table.resolve(destination);

        if (!route) {
            return reject("No matching route.");
        }

        if (route->targetType == GatewayType::Local) {
            return {
                true,
                "VPC internal route",
                "Local"
            };
        }

        auto gatewayIterator = gateways.find(route->targetId);

        if (
            gatewayIterator == gateways.end() ||
            !gatewayIterator->second.available
        ) {
            return reject("Gateway missing or unavailable.");
        }

        const Gateway& gateway = gatewayIterator->second;

        if (gateway.type == GatewayType::Internet) {
            if (subnet->type != SubnetType::Public) {
                return reject(
                    "Internet gateway requires public subnet routing."
                );
            }

            return {
                true,
                "Traffic can use internet gateway.",
                "Public Subnet -> Internet Gateway"
            };
        }

        if (gateway.type == GatewayType::NAT) {
            if (subnet->type != SubnetType::Private) {
                return reject(
                    "NAT route requires private source subnet."
                );
            }

            auto natSubnet = subnets.find(gateway.subnetId);

            if (
                natSubnet == subnets.end() ||
                natSubnet->second.type != SubnetType::Public
            ) {
                return reject(
                    "NAT gateway must reside in a public subnet."
                );
            }

            const RouteTable& natTable =
                routeTables.at(natSubnet->second.routeTableId);

            optional<Route> internetRoute =
                natTable.resolve(destination);

            if (
                !internetRoute ||
                internetRoute->targetType != GatewayType::Internet
            ) {
                return reject(
                    "NAT gateway has no internet route."
                );
            }

            auto internetGateway = gateways.find(
                internetRoute->targetId
            );

            if (
                internetGateway == gateways.end() ||
                !internetGateway->second.available
            ) {
                return reject("Internet gateway unavailable.");
            }

            return {
                true,
                "Private subnet can access external destination.",
                "Private Subnet -> NAT Gateway -> Internet Gateway"
            };
        }

        return reject("Unsupported route target.");
    }

    void printReport() const {
        cout << "\nVPC GOVERNANCE REPORT\n";
        cout << "VPC: " << id << "\n";
        cout << "Region: " << region << "\n";
        cout << "Subnets: " << subnets.size() << "\n";
        cout << "Gateways: " << gateways.size() << "\n";
        cout << "Route tables: " << routeTables.size() << "\n";

        for (const auto& [subnetId, subnet] : subnets) {
            cout << "\nSubnet: " << subnetId
                 << " | CIDR: "
                 << IPv4::format(subnet.network.network)
                 << "/" << subnet.network.prefix
                 << " | Instances: "
                 << subnet.instances.size()
                 << "\n";
        }
    }
};

void runTests(VPC& vpc) {
    auto publicTraffic = vpc.evaluate(
        "10.0.1.10", "8.8.8.8"
    );

    auto privateTraffic = vpc.evaluate(
        "10.0.2.10", "8.8.8.8"
    );

    auto internalTraffic = vpc.evaluate(
        "10.0.2.10", "10.0.1.10"
    );

    auto invalidTraffic = vpc.evaluate(
        "192.168.1.10", "8.8.8.8"
    );

    if (!publicTraffic.allowed) {
        throw NetworkError("Public route test failed.");
    }

    if (!privateTraffic.allowed) {
        throw NetworkError("Private NAT route test failed.");
    }

    if (!internalTraffic.allowed) {
        throw NetworkError("Local routing test failed.");
    }

    if (invalidTraffic.allowed) {
        throw NetworkError("External source validation failed.");
    }

    cout << "\nAll routing assertions passed.\n";
}

int main() {
    try {
        VPC vpc(
            "vpc-production",
            "10.0.0.0/16",
            "ap-south-1"
        );

        vpc.addRouteTable("rt-public");
        vpc.addRouteTable("rt-private");

        vpc.addGateway({
            "igw-01",
            GatewayType::Internet,
            true,
            ""
        });

        vpc.addSubnet(
            "subnet-public",
            "10.0.1.0/24",
            SubnetType::Public,
            "ap-south-1a",
            "rt-public"
        );

        vpc.addSubnet(
            "subnet-private",
            "10.0.2.0/24",
            SubnetType::Private,
            "ap-south-1a",
            "rt-private"
        );

        vpc.addGateway({
            "nat-01",
            GatewayType::NAT,
            true,
            "subnet-public"
        });

        vpc.getRouteTable("rt-public").addRoute(
            "10.0.0.0/16",
            GatewayType::Local
        );

        vpc.getRouteTable("rt-public").addRoute(
            "0.0.0.0/0",
            GatewayType::Internet,
            "igw-01"
        );

        vpc.getRouteTable("rt-private").addRoute(
            "10.0.0.0/16",
            GatewayType::Local
        );

        vpc.getRouteTable("rt-private").addRoute(
            "0.0.0.0/0",
            GatewayType::NAT,
            "nat-01"
        );

        vpc.allocateInstance("subnet-public", "web-01");
        vpc.allocateInstance("subnet-private", "app-01");

        vpc.printReport();

        cout << "\nTRAFFIC EVALUATION\n";

        vector<pair<string, string>> scenarios = {
            {"10.0.1.10", "8.8.8.8"},
            {"10.0.2.10", "8.8.8.8"},
            {"10.0.2.10", "10.0.1.10"},
            {"192.168.1.10", "8.8.8.8"}
        };

        for (const auto& [source, destination] : scenarios) {
            TrafficResult result = vpc.evaluate(
                source,
                destination
            );

            cout << source << " -> " << destination
                 << "\nAllowed: "
                 << boolalpha << result.allowed
                 << "\nReason: " << result.reason
                 << "\nPath: " << result.path
                 << "\n\n";
        }

        runTests(vpc);

        // A malformed CIDR must be rejected before configuration changes.
        try {
            CIDR::parse("10.0.1.10/24");
            throw NetworkError("Malformed CIDR was accepted.");
        } catch (const NetworkError& error) {
            cout << "Expected validation error: "
                 << error.what() << "\n";
        }

    } catch (const exception& error) {
        cerr << "Network engine failure: "
             << error.what() << "\n";
        return 1;
    }

    return 0;
}
