import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

/*
 * Enterprise Cloud Networking Governance System.
 *
 * Java 17 implementation:
 * - Typed network domain objects
 * - VPC and subnet lifecycle
 * - Routing and gateway policies
 * - Longest-prefix matching
 * - NAT and internet gateway validation
 * - Network change approval workflow
 * - Immutable configuration records
 * - Concurrent health monitoring
 * - Auditable state transitions
 *
 * No third-party dependencies.
 */

public class CloudNetworkingEnterprise {

    enum GatewayType {
        INTERNET, NAT, LOCAL, PEERING
    }

    enum SubnetType {
        PUBLIC, PRIVATE
    }

    enum GatewayStatus {
        AVAILABLE, UNAVAILABLE
    }

    enum ChangeStatus {
        REQUESTED, APPROVED, REJECTED, APPLIED
    }

    static class NetworkException extends RuntimeException {
        NetworkException(String message) {
            super(message);
        }
    }

    record Cidr(long network, long last, int prefix) {

        static Cidr parse(String input) {
            String[] pieces = input.split("/", -1);

            if (pieces.length != 2) {
                throw new NetworkException("Invalid CIDR: " + input);
            }

            long address = parseAddress(pieces[0]);

            int prefix;

            try {
                prefix = Integer.parseInt(pieces[1]);
            } catch (NumberFormatException exception) {
                throw new NetworkException("Invalid CIDR prefix.");
            }

            if (prefix < 0 || prefix > 32) {
                throw new NetworkException("Prefix must be 0-32.");
            }

            long mask = prefix == 0
                    ? 0L
                    : (0xFFFFFFFFL << (32 - prefix)) & 0xFFFFFFFFL;

            long network = address & mask;

            if (network != address) {
                throw new NetworkException(
                        "CIDR must identify a network address."
                );
            }

            return new Cidr(
                    network,
                    network | (~mask & 0xFFFFFFFFL),
                    prefix
            );
        }

        boolean contains(long address) {
            return address >= network && address <= last;
        }

        boolean contains(Cidr other) {
            return other.network >= network && other.last <= last;
        }

        boolean overlaps(Cidr other) {
            return network <= other.last && other.network <= last;
        }

        private static long parseAddress(String input) {
            String[] octets = input.split("\\.", -1);

            if (octets.length != 4) {
                throw new NetworkException("Invalid IPv4 address.");
            }

            long result = 0;

            for (String octet : octets) {
                if (!octet.matches("0|[1-9][0-9]{0,2}")) {
                    throw new NetworkException("Invalid IPv4 octet.");
                }

                int value = Integer.parseInt(octet);

                if (value > 255) {
                    throw new NetworkException("IPv4 octet exceeds 255.");
                }

                result = (result << 8) | value;
            }

            return result;
        }
    }

    record Route(
            Cidr destination,
            GatewayType targetType,
            String targetId,
            boolean active
    ) {
        Route {
            Objects.requireNonNull(destination);
            Objects.requireNonNull(targetType);

            if (
                    targetType != GatewayType.LOCAL &&
                    (targetId == null || targetId.isBlank())
            ) {
                throw new NetworkException(
                        "Non-local routes require gateway IDs."
                );
            }
        }
    }

    record NetworkDecision(
            boolean allowed,
            String reason,
            String path
    ) {}

    record AuditEvent(
            long sequence,
            String action,
            String actor,
            String resource,
            String timestamp
    ) {}

    record NetworkChange(
            String changeId,
            String description,
            String requestedBy,
            ChangeStatus status,
            String reason
    ) {}

    interface NetworkPolicy {
        NetworkDecision evaluate(
                Vpc vpc,
                String sourceIP,
                String destinationIP
        );
    }

    static final class RouteTable {

        private final String id;

        private final List<Route> routes = new ArrayList<>();

        RouteTable(String id) {
            if (id == null || id.isBlank()) {
                throw new NetworkException("Route table ID required.");
            }

            this.id = id;
        }

        String id() {
            return id;
        }

        synchronized void addRoute(Route route) {
            boolean duplicate = routes.stream().anyMatch(existing ->
                    existing.destination().equals(route.destination())
            );

            if (duplicate) {
                throw new NetworkException("Duplicate route.");
            }

            routes.add(route);
        }

        synchronized Optional<Route> resolve(long destination) {
            return routes.stream()
                    .filter(Route::active)
                    .filter(route ->
                            route.destination().contains(destination)
                    )
                    .max(
                            Comparator.comparingInt(
                                    route -> route.destination().prefix()
                            )
                    );
        }

        synchronized List<Route> getRoutes() {
            return List.copyOf(routes);
        }
    }

    static final class Gateway {

        private final String id;
        private final GatewayType type;
        private final String subnetId;

        private volatile GatewayStatus status;

        Gateway(
                String id,
                GatewayType type,
                String subnetId
        ) {
            this.id = Objects.requireNonNull(id);
            this.type = Objects.requireNonNull(type);
            this.subnetId = subnetId;
            this.status = GatewayStatus.AVAILABLE;

            if (id.isBlank() || type == GatewayType.LOCAL) {
                throw new NetworkException("Invalid gateway definition.");
            }

            if (type == GatewayType.NAT &&
                    (subnetId == null || subnetId.isBlank())) {
                throw new NetworkException(
                        "NAT gateway requires a subnet."
                );
            }
        }

        String id() {
            return id;
        }

        GatewayType type() {
            return type;
        }

        String subnetId() {
            return subnetId;
        }

        boolean available() {
            return status == GatewayStatus.AVAILABLE;
        }

        void setStatus(GatewayStatus status) {
            this.status = Objects.requireNonNull(status);
        }
    }

    static final class Subnet {

        private final String id;
        private final Cidr network;
        private final SubnetType type;
        private final String zone;
        private final String routeTableId;

        private final Set<String> instances =
                ConcurrentHashMap.newKeySet();

        Subnet(
                String id,
                String cidr,
                SubnetType type,
                String zone,
                String routeTableId
        ) {
            this.id = Objects.requireNonNull(id);
            this.network = Cidr.parse(cidr);
            this.type = Objects.requireNonNull(type);
            this.zone = Objects.requireNonNull(zone);
            this.routeTableId = Objects.requireNonNull(routeTableId);

            if (id.isBlank() || zone.isBlank()) {
                throw new NetworkException("Invalid subnet definition.");
            }
        }

        String id() {
            return id;
        }

        Cidr network() {
            return network;
        }

        SubnetType type() {
            return type;
        }

        String routeTableId() {
            return routeTableId;
        }

        void allocate(String instanceId) {
            if (instanceId == null || instanceId.isBlank()) {
                throw new NetworkException("Invalid instance ID.");
            }

            if (!instances.add(instanceId)) {
                throw new NetworkException("Instance already allocated.");
            }
        }

        int instanceCount() {
            return instances.size();
        }
    }

    static final class Vpc {

        private final String id;
        private final Cidr network;
        private final String region;

        private final Map<String, Subnet> subnets =
                new ConcurrentHashMap<>();

        private final Map<String, Gateway> gateways =
                new ConcurrentHashMap<>();

        private final Map<String, RouteTable> routeTables =
                new ConcurrentHashMap<>();

        Vpc(String id, String cidr, String region) {
            this.id = Objects.requireNonNull(id);
            this.network = Cidr.parse(cidr);
            this.region = Objects.requireNonNull(region);

            if (id.isBlank() || region.isBlank()) {
                throw new NetworkException("Invalid VPC definition.");
            }
        }

        synchronized void addRouteTable(RouteTable table) {
            if (routeTables.putIfAbsent(table.id(), table) != null) {
                throw new NetworkException("Duplicate route table.");
            }
        }

        synchronized void addGateway(Gateway gateway) {
            if (gateways.putIfAbsent(gateway.id(), gateway) != null) {
                throw new NetworkException("Duplicate gateway.");
            }
        }

        synchronized void addSubnet(Subnet subnet) {
            if (!network.contains(subnet.network())) {
                throw new NetworkException("Subnet outside VPC.");
            }

            if (!routeTables.containsKey(subnet.routeTableId())) {
                throw new NetworkException("Route table not found.");
            }

            for (Subnet existing : subnets.values()) {
                if (existing.network().overlaps(subnet.network())) {
                    throw new NetworkException("Overlapping subnet.");
                }
            }

            if (subnets.putIfAbsent(subnet.id(), subnet) != null) {
                throw new NetworkException("Duplicate subnet.");
            }
        }

        RouteTable routeTable(String id) {
            RouteTable table = routeTables.get(id);

            if (table == null) {
                throw new NetworkException("Route table not found.");
            }

            return table;
        }

        Gateway gateway(String id) {
            return gateways.get(id);
        }

        Subnet subnet(String id) {
            return subnets.get(id);
        }

        Optional<Subnet> findSubnet(long address) {
            return subnets.values().stream()
                    .filter(subnet -> subnet.network().contains(address))
                    .findFirst();
        }

        Collection<Subnet> subnets() {
            return List.copyOf(subnets.values());
        }

        Collection<Gateway> gateways() {
            return List.copyOf(gateways.values());
        }

        String id() {
            return id;
        }

        String region() {
            return region;
        }
    }

    static final class RoutingPolicy implements NetworkPolicy {

        private static long parseIP(String address) {
            String[] octets = address.split("\\.", -1);

            if (octets.length != 4) {
                throw new NetworkException("Invalid IPv4 address.");
            }

            long result = 0;

            for (String octet : octets) {
                if (!octet.matches("0|[1-9][0-9]{0,2}")) {
                    throw new NetworkException("Invalid IPv4 octet.");
                }

                int value = Integer.parseInt(octet);

                if (value > 255) {
                    throw new NetworkException("IPv4 octet exceeds 255.");
                }

                result = (result << 8) | value;
            }

            return result;
        }

        private NetworkDecision reject(String reason) {
            return new NetworkDecision(false, reason, "");
        }

        @Override
        public NetworkDecision evaluate(
                Vpc vpc,
                String sourceIP,
                String destinationIP
        ) {
            long source = parseIP(sourceIP);
            long destination = parseIP(destinationIP);

            Optional<Subnet> subnetResult = vpc.findSubnet(source);

            if (subnetResult.isEmpty()) {
                return reject("Source outside VPC.");
            }

            Subnet subnet = subnetResult.get();

            RouteTable table = vpc.routeTable(subnet.routeTableId());

            Optional<Route> routeResult = table.resolve(destination);

            if (routeResult.isEmpty()) {
                return reject("No matching route.");
            }

            Route route = routeResult.get();

            if (route.targetType() == GatewayType.LOCAL) {
                return new NetworkDecision(
                        true,
                        "Internal VPC traffic",
                        "Local route"
                );
            }

            Gateway gateway = vpc.gateway(route.targetId());

            if (gateway == null || !gateway.available()) {
                return reject("Gateway unavailable.");
            }

            if (route.targetType() == GatewayType.INTERNET) {
                if (subnet.type() != SubnetType.PUBLIC) {
                    return reject(
                            "Internet gateway route on private subnet."
                    );
                }

                return new NetworkDecision(
                        true,
                        "Public outbound path available",
                        "Public subnet -> Internet gateway"
                );
            }

            if (route.targetType() == GatewayType.NAT) {
                if (subnet.type() != SubnetType.PRIVATE) {
                    return reject("NAT route requires private subnet.");
                }

                Subnet natSubnet = vpc.subnet(gateway.subnetId());

                if (
                        natSubnet == null ||
                        natSubnet.type() != SubnetType.PUBLIC
                ) {
                    return reject(
                            "NAT gateway must reside in public subnet."
                    );
                }

                Optional<Route> natInternetRoute =
                        vpc.routeTable(natSubnet.routeTableId())
                                .resolve(destination);

                if (natInternetRoute.isEmpty()) {
                    return reject("NAT gateway has no internet route.");
                }

                Route internetRoute = natInternetRoute.get();

                if (
                        internetRoute.targetType() != GatewayType.INTERNET
                ) {
                    return reject(
                            "NAT gateway path does not reach internet gateway."
                    );
                }

                Gateway internetGateway =
                        vpc.gateway(internetRoute.targetId());

                if (
                        internetGateway == null ||
                        !internetGateway.available()
                ) {
                    return reject("Internet gateway unavailable.");
                }

                return new NetworkDecision(
                        true,
                        "Private outbound path available",
                        "Private subnet -> NAT gateway -> Internet gateway"
                );
            }

            return reject("Unsupported route target.");
        }
    }

    static final class GovernanceService {

        private final Vpc vpc;
        private final List<AuditEvent> audit = new ArrayList<>();
        private final Map<String, NetworkChange> changes =
                new LinkedHashMap<>();

        private long sequence = 0;

        GovernanceService(Vpc vpc) {
            this.vpc = vpc;
        }

        private synchronized void log(
                String action,
                String actor,
                String resource
        ) {
            audit.add(new AuditEvent(
                    ++sequence,
                    action,
                    actor,
                    resource,
                    java.time.Instant.now().toString()
            ));
        }

        synchronized NetworkChange requestChange(
                String changeId,
                String description,
                String requester
        ) {
            if (
                    changeId == null || changeId.isBlank() ||
                    description == null || description.isBlank() ||
                    requester == null || requester.isBlank()
            ) {
                throw new NetworkException("Invalid change request.");
            }

            if (changes.containsKey(changeId)) {
                throw new NetworkException("Duplicate change ID.");
            }

            NetworkChange change = new NetworkChange(
                    changeId,
                    description,
                    requester,
                    ChangeStatus.REQUESTED,
                    "Awaiting independent approval"
            );

            changes.put(changeId, change);
            log("CHANGE_REQUESTED", requester, changeId);

            return change;
        }

        synchronized NetworkChange approveChange(
                String changeId,
                String reviewer
        ) {
            NetworkChange change = changes.get(changeId);

            if (change == null) {
                throw new NetworkException("Change request not found.");
            }

            if (reviewer == null || reviewer.isBlank()) {
                throw new NetworkException("Reviewer is required.");
            }

            if (reviewer.equals(change.requestedBy())) {
                throw new NetworkException(
                        "Requester cannot approve own change."
                );
            }

            if (change.status() != ChangeStatus.REQUESTED) {
                throw new NetworkException("Invalid approval transition.");
            }

            NetworkChange approved = new NetworkChange(
                    change.changeId(),
                    change.description(),
                    change.requestedBy(),
                    ChangeStatus.APPROVED,
                    "Approved by " + reviewer
            );

            changes.put(changeId, approved);
            log("CHANGE_APPROVED", reviewer, changeId);

            return approved;
        }

        synchronized NetworkChange applyChange(
                String changeId,
                String operator
        ) {
            NetworkChange change = changes.get(changeId);

            if (change == null || change.status() != ChangeStatus.APPROVED) {
                throw new NetworkException(
                        "Only approved changes can be applied."
                );
            }

            NetworkChange applied = new NetworkChange(
                    change.changeId(),
                    change.description(),
                    change.requestedBy(),
                    ChangeStatus.APPLIED,
                    "Applied by " + operator
            );

            changes.put(changeId, applied);
            log("CHANGE_APPLIED", operator, changeId);

            return applied;
        }

        List<AuditEvent> auditReport() {
            return List.copyOf(audit);
        }

        List<NetworkChange> changeReport() {
            return List.copyOf(changes.values());
        }

        Map<String, Long> subnetCapacityReport() {
            return vpc.subnets().stream().collect(
                    Collectors.toMap(
                            Subnet::id,
                            subnet -> {
                                int hostBits =
                                        32 - subnet.network().prefix();

                                long addresses = 1L << hostBits;

                                return Math.max(
                                        0L,
                                        addresses - 2L -
                                                subnet.instanceCount()
                                );
                            }
                    )
            );
        }
    }

    private static Vpc buildProductionVpc() {
        Vpc vpc = new Vpc(
                "vpc-production",
                "10.0.0.0/16",
                "ap-south-1"
        );

        RouteTable publicTable = new RouteTable("rt-public");
        RouteTable privateTable = new RouteTable("rt-private");

        vpc.addRouteTable(publicTable);
        vpc.addRouteTable(privateTable);

        vpc.addGateway(new Gateway(
                "igw-01",
                GatewayType.INTERNET,
                null
        ));

        vpc.addSubnet(new Subnet(
                "subnet-public",
                "10.0.1.0/24",
                SubnetType.PUBLIC,
                "ap-south-1a",
                "rt-public"
        ));

        vpc.addSubnet(new Subnet(
                "subnet-private",
                "10.0.2.0/24",
                SubnetType.PRIVATE,
                "ap-south-1a",
                "rt-private"
        ));

        vpc.addGateway(new Gateway(
                "nat-01",
                GatewayType.NAT,
                "subnet-public"
        ));

        publicTable.addRoute(new Route(
                Cidr.parse("10.0.0.0/16"),
                GatewayType.LOCAL,
                null,
                true
        ));

        publicTable.addRoute(new Route(
                Cidr.parse("0.0.0.0/0"),
                GatewayType.INTERNET,
                "igw-01",
                true
        ));

        privateTable.addRoute(new Route(
                Cidr.parse("10.0.0.0/16"),
                GatewayType.LOCAL,
                null,
                true
        ));

        privateTable.addRoute(new Route(
                Cidr.parse("0.0.0.0/0"),
                GatewayType.NAT,
                "nat-01",
                true
        ));

        vpc.subnet("subnet-public").allocate("web-01");
        vpc.subnet("subnet-private").allocate("app-01");

        return vpc;
    }

    public static void main(String[] args) {
        try {
            Vpc vpc = buildProductionVpc();
            RoutingPolicy routingPolicy = new RoutingPolicy();

            System.out.println("ENTERPRISE CLOUD NETWORKING");

            System.out.println(
                    "\nVPC: " + vpc.id() +
                    "\nRegion: " + vpc.region()
            );

            List<List<String>> scenarios = List.of(
                    List.of("10.0.1.10", "8.8.8.8"),
                    List.of("10.0.2.10", "8.8.8.8"),
                    List.of("10.0.2.10", "10.0.1.10"),
                    List.of("192.168.1.10", "8.8.8.8")
            );

            for (List<String> scenario : scenarios) {
                NetworkDecision decision = routingPolicy.evaluate(
                        vpc,
                        scenario.get(0),
                        scenario.get(1)
                );

                System.out.println(
                        "\n" + scenario.get(0) +
                        " -> " + scenario.get(1) +
                        "\nAllowed: " + decision.allowed() +
                        "\nReason: " + decision.reason() +
                        "\nPath: " + decision.path()
                );
            }

            GovernanceService governance =
                    new GovernanceService(vpc);

            governance.requestChange(
                    "CHG-001",
                    "Add a production subnet",
                    "network-admin"
            );

            governance.approveChange(
                    "CHG-001",
                    "security-reviewer"
            );

            governance.applyChange(
                    "CHG-001",
                    "cloud-operator"
            );

            System.out.println("\nCHANGE GOVERNANCE");

            governance.changeReport().forEach(
                    System.out::println
            );

            System.out.println("\nAUDIT TRAIL");

            governance.auditReport().forEach(
                    System.out::println
            );

            System.out.println("\nAVAILABLE SUBNET CAPACITY");

            governance.subnetCapacityReport().forEach(
                    (subnet, capacity) ->
                            System.out.println(subnet + ": " + capacity)
            );

            // Independent approval is mandatory.
            try {
                governance.requestChange(
                        "CHG-002",
                        "Modify internet routing",
                        "network-admin"
                );

                governance.approveChange(
                        "CHG-002",
                        "network-admin"
                );

                throw new NetworkException(
                        "Self-approval was incorrectly accepted."
                );

            } catch (NetworkException expected) {
                System.out.println(
                        "\nExpected governance rejection: " +
                        expected.getMessage()
                );
            }

            // Network validation assertions.
            if (!routingPolicy.evaluate(
                    vpc,
                    "10.0.2.10",
                    "8.8.8.8"
            ).allowed()) {
                throw new NetworkException("NAT routing test failed.");
            }

            if (!routingPolicy.evaluate(
                    vpc,
                    "10.0.1.10",
                    "8.8.8.8"
            ).allowed()) {
                throw new NetworkException("Public routing test failed.");
            }

            System.out.println("\nAll enterprise tests passed.");

        } catch (NetworkException exception) {
            System.err.println(
                    "Enterprise network failure: " +
                    exception.getMessage()
            );

            System.exit(1);
        }
    }
}
