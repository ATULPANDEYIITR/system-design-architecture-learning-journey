# Cloud Networking: VPC, Subnets, Routing, and Gateways

## 1. Domain Overview

Cloud networking provides isolated, configurable network environments for deploying applications, databases, computing instances, and distributed services.

A Virtual Private Cloud (VPC) is a logically isolated network defined within a cloud provider's infrastructure. It provides control over IP addressing, subnet allocation, routing, and network connectivity.

The implementations model a production network using the following address space:

| Component | Configuration |
|---|---|
| VPC | `10.0.0.0/16` |
| Region | `ap-south-1` |
| Public subnet | `10.0.1.0/24` |
| Private subnet | `10.0.2.0/24` |
| Internet gateway | `igw-01` |
| NAT gateway | `nat-01` |
| Public route table | `rt-public` |
| Private route table | `rt-private` |

The design separates public-facing services from internal application workloads.

## 2. Network Architecture

The logical architecture is:

    Cloud Region: ap-south-1
    |
    +-- VPC: 10.0.0.0/16
        |
        +-- Public Subnet: 10.0.1.0/24
        |   |
        |   +-- Web Server
        |   +-- Public Route Table
        |   +-- Internet Gateway
        |   +-- NAT Gateway
        |
        +-- Private Subnet: 10.0.2.0/24
            |
            +-- Application Server
            +-- Private Route Table
            +-- NAT Gateway Route

The architecture uses separate routing policies for public and private subnets.

A public subnet has a route to an Internet Gateway. A private subnet uses a NAT Gateway for outbound internet connectivity.

A subnet is not automatically public merely because it uses a public IP address. Public routing, address translation, and applicable security policies must all be considered.

## 3. Virtual Private Cloud

A VPC defines an isolated IP address space.

The example uses `10.0.0.0/16`, providing 65,536 IPv4 addresses.

A CIDR block contains a network address and prefix length.

For example:

| CIDR | Total IPv4 addresses |
|---|---:|
| `10.0.0.0/16` | 65,536 |
| `10.0.1.0/24` | 256 |
| `10.0.2.0/24` | 256 |
| `10.0.1.0/25` | 128 |
| `10.0.1.0/26` | 64 |

The prefix determines the number of network and host bits.

The implementations validate:

- Correct IPv4 address syntax.
- Valid CIDR prefix lengths.
- Network alignment.
- Subnet containment within the VPC.
- Absence of overlapping subnet ranges.
- Consistent IP addressing.

Subnet allocation must be planned before deploying workloads because overlapping address ranges complicate routing, peering, and hybrid connectivity.

## 4. Subnet Architecture

A subnet is a smaller address range allocated from a VPC.

### 4.1 Public subnet

A public subnet has a routing path to an Internet Gateway.

Typical workloads include:

- Public web servers.
- Load balancers.
- Bastion hosts.
- NAT Gateways.

A public subnet does not automatically expose every instance to the internet. Address assignment and security policies remain important.

### 4.2 Private subnet

A private subnet does not directly route internet traffic through an Internet Gateway.

Typical workloads include:

- Application servers.
- Databases.
- Internal services.
- Background processing systems.

Private instances can access external services through a NAT Gateway when the routing configuration supports it.

### 4.3 Availability zones

An availability zone represents an isolated infrastructure location within a cloud region.

Deploying subnets and gateways across multiple availability zones improves resilience.

A production architecture can distribute public and private subnets across multiple zones rather than relying on a single subnet in one zone.

## 5. Routing Tables

A route table determines where network packets should be forwarded.

A route contains:

- Destination CIDR.
- Target type.
- Target identifier.
- Active or inactive state.

Example public routing table:

| Destination | Target |
|---|---|
| `10.0.0.0/16` | Local |
| `0.0.0.0/0` | Internet Gateway |

Example private routing table:

| Destination | Target |
|---|---|
| `10.0.0.0/16` | Local |
| `0.0.0.0/0` | NAT Gateway |

### 5.1 Local routes

A local route provides communication between resources within the VPC address space, subject to network security controls.

The VPC local route is distinct from an Internet Gateway or NAT Gateway.

### 5.2 Default routes

The route `0.0.0.0/0` matches all IPv4 destinations that do not have a more specific matching route.

It is commonly used for internet-bound traffic.

### 5.3 Longest-prefix matching

When several routes match a destination, routing selects the route with the longest matching prefix.

For example:

| Destination | Target |
|---|---|
| `10.0.0.0/16` | Local |
| `10.0.2.0/24` | Peering connection |
| `0.0.0.0/0` | Internet Gateway |

Traffic destined for `10.0.2.10` selects the `/24` route rather than the `/16` or `/0` route.

This mechanism allows specific network paths to override broader routes.

## 6. Internet Gateway

An Internet Gateway provides connectivity between a VPC and the public internet.

The public subnet routing configuration directs external traffic to the Internet Gateway.

Typical traffic path:

    Public Instance
        |
        v
    Public Route Table
        |
        v
    Internet Gateway
        |
        v
    Internet

The Internet Gateway does not independently make a private subnet public.

An instance generally needs an appropriate public address and applicable security permissions for direct internet communication.

The gateway must be available and correctly associated with the VPC.

## 7. NAT Gateway

Network Address Translation allows private resources to communicate with external destinations without requiring direct inbound internet connectivity.

The NAT Gateway performs address translation for outbound connections.

Traffic path:

    Private Application Server
        |
        v
    Private Route Table
        |
        v
    NAT Gateway
        |
        v
    Public Subnet
        |
        v
    Internet Gateway
        |
        v
    External Service

The return traffic for an established translated connection is handled through the NAT connection state.

A NAT Gateway does not replace an Internet Gateway. It depends on a suitable internet path through the public subnet.

Production deployments should consider:

- NAT availability.
- Availability-zone placement.
- Cross-zone data transfer.
- Bandwidth requirements.
- Connection limits.
- Failure recovery.
- Egress monitoring.
- High availability.

A NAT Gateway is not a general replacement for firewall rules, security groups, or network access control lists.

## 8. Routing and Traffic Evaluation

The implementations evaluate network traffic using the following inputs:

| Input | Meaning |
|---|---|
| Source IP | Originating resource address |
| Destination IP | Intended destination |
| Source subnet | Subnet containing the source |
| Route table | Routing policy associated with the subnet |
| Matching route | Most specific active route |
| Gateway | Selected forwarding target |
| Gateway state | Whether the gateway is available |

The routing engine evaluates the destination using longest-prefix matching.

The result includes:

- Whether a routing path is available.
- The selected gateway.
- The selected route.
- The forwarding path.
- A failure reason when the path is invalid.

Routing eligibility is not equivalent to complete network connectivity. Security groups, network ACLs, firewall rules, DNS resolution, transport protocols, and application availability must also be evaluated in a real deployment.

## 9. Python Implementation

The Python program models a VPC using dataclasses, enumerations, dictionaries, sets, and standard-library IP address utilities.

### Main components

| Component | Responsibility |
|---|---|
| `VPC` | Network boundary and configuration management |
| `Subnet` | Address allocation and workload membership |
| `RouteTable` | Route storage and destination matching |
| `Route` | Destination and forwarding target |
| `Gateway` | Internet, NAT, and other gateway states |
| `evaluate_traffic()` | Traffic-path evaluation |
| `validate_routes()` | Gateway and route validation |
| `export_configuration()` | JSON configuration export |

The implementation uses Python's `ipaddress` module for IPv4 and CIDR validation.

Dictionaries provide efficient identifier-based resource lookup. Sets prevent duplicate instance allocations.

The route resolver selects the matching route with the greatest prefix length.

The export operation writes a temporary file and replaces the destination file after successful serialization.

This reduces the risk of leaving a partially written configuration.

### Executing the program

Save the implementation as `cloud_networking.py`.

Run:

`python cloud_networking.py`

Export the configuration to a specific location:

`python cloud_networking.py --export network-state.json`

The script includes assertions for public routing, private NAT routing, internal routing, invalid sources, longest-prefix matching, and overlapping subnet rejection.

## 10. JavaScript Implementation

The JavaScript implementation emphasizes event-driven network management and asynchronous operations.

### Main components

| Component | Responsibility |
|---|---|
| `CloudNetwork` | Network resource management |
| `RouteTable` | Route registration and resolution |
| `parseCIDR()` | IPv4 CIDR processing |
| `evaluate()` | Traffic policy evaluation |
| `updateGatewayHealth()` | Gateway health transitions |
| `healthReport()` | Asynchronous gateway inspection |
| `snapshot()` | Network state serialization |
| `save()` | Persistent JSON configuration |

The implementation uses:

- `Map` for resource registries.
- `Set` for instance allocation.
- `EventEmitter` for network events.
- `Promise.all()` for concurrent health inspection.
- `crypto.randomUUID()` for audit event identifiers.
- Node.js file-system APIs for persistence.

Network changes generate events such as:

- `route-table.created`
- `subnet.created`
- `gateway.created`
- `instance.allocated`
- `gateway.health-changed`

The event sequence provides an auditable record of configuration changes.

The gateway health update demonstrates failure handling. When a NAT Gateway becomes unavailable, private outbound routing is denied.

### Executing the program

Save as `cloud_networking.js`.

Run:

`node cloud_networking.js`

The program creates `cloud-network-state.json` in the current working directory.

The JavaScript CIDR implementation is deliberately limited to IPv4. A production implementation should use a thoroughly tested IP address library when IPv6 support and advanced address normalization are required.

## 11. C++17 Implementation

The C++ program focuses on efficient route evaluation and explicit network domain modeling.

### Main components

| Component | Responsibility |
|---|---|
| `IPv4` | Address parsing and formatting |
| `CIDR` | Network range representation |
| `Route` | Forwarding policy |
| `RouteTable` | Route storage and matching |
| `Gateway` | Gateway configuration |
| `Subnet` | Network segment representation |
| `VPC` | Resource ownership and routing |
| `TrafficResult` | Structured routing outcome |

The implementation uses:

- `std::map` for resource registries.
- `std::set` for unique instance allocation.
- `std::vector` for route collections.
- `std::optional` for missing route results.
- `std::exception` for failure handling.

The route resolver uses a linear search over active routes and selects the highest matching prefix.

If a route table contains R routes, a lookup requires O(R) comparisons.

For larger routing systems, a prefix trie or radix tree can improve lookup performance.

The program separates parsing, network modeling, route selection, and traffic evaluation to keep responsibilities explicit.

### Compilation

Save as `cloud_networking.cpp`.

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic cloud_networking.cpp -o cloud_networking`

Run:

`./cloud_networking`

On Windows:

`cloud_networking.exe`

## 12. Java 17 Enterprise Implementation

The Java program models network configuration as an enterprise domain with separate routing and governance services.

### Domain objects

| Type | Responsibility |
|---|---|
| `Vpc` | Network resource ownership |
| `Subnet` | Address allocation |
| `Cidr` | IPv4 range representation |
| `RouteTable` | Forwarding decisions |
| `Gateway` | Gateway state management |
| `Route` | Routing configuration |
| `NetworkDecision` | Traffic evaluation result |
| `NetworkChange` | Configuration change request |
| `AuditEvent` | Governance record |

### Enterprise governance

Network configuration changes follow this lifecycle:

    Requested
        |
        v
    Independent Approval
        |
        v
    Approved
        |
        v
    Applied

The `GovernanceService` enforces independent approval.

A requester cannot approve their own change.

The implementation distinguishes between a proposed configuration change, an approval decision, and the actual application of the change.

This separation is important in enterprise environments where production network modifications require authorization and traceability.

The service also generates subnet capacity reports and audit records.

### Compilation and execution

Save as `CloudNetworkingEnterprise.java`.

Compile:

`javac CloudNetworkingEnterprise.java`

Run:

`java CloudNetworkingEnterprise`

The program requires Java 17 because it uses records and modern collection features.

## 13. PostgreSQL Database Architecture

The PostgreSQL implementation provides a relational model for network configuration and governance.

### Main entities

| Table | Purpose |
|---|---|
| `network_operators` | Network management identities |
| `vpcs` | Virtual private clouds |
| `subnets` | Network segments |
| `route_tables` | Routing policy containers |
| `routes` | Destination and gateway mappings |
| `gateways` | Internet, NAT, and peering gateways |
| `network_instances` | Workload addresses |
| `network_changes` | Configuration change requests |
| `change_approvals` | Independent review decisions |
| `traffic_evaluations` | Routing evaluation history |
| `network_audit` | Audit events |

### Data relationships

    VPC
     |
     +-- Route Tables
     |     |
     |     +-- Routes
     |
     +-- Subnets
     |     |
     |     +-- Instances
     |
     +-- Gateways
     |
     +-- Network Changes
            |
            +-- Change Approvals
            |
            +-- Audit Records

### Database integrity

Primary keys uniquely identify resources.

Foreign keys preserve relationships between VPCs, subnets, route tables, and gateways.

Unique constraints prevent duplicate identifiers and duplicate route destinations within the same route table.

Check constraints enforce valid network states and gateway configuration requirements.

Triggers enforce subnet containment, overlapping subnet rejection, private IP assignment, gateway-route consistency, and approval authorization.

### CIDR operations

PostgreSQL provides native network data types.

The implementation uses:

- `CIDR` for network ranges.
- `INET` for individual IP addresses.
- `network()` to obtain the network address.
- `broadcast()` to obtain the IPv4 broadcast address.
- `masklen()` to obtain the prefix length.
- `<<=` to check network containment.
- `&&` to identify overlapping networks.

These operators avoid storing IP addresses as ordinary text and allow database-level network validation.

### Route selection

The `resolve_route()` function uses CIDR containment and descending prefix length.

The most specific matching route is returned.

The `evaluate_traffic()` function then evaluates the gateway type, availability, subnet classification, and NAT forwarding path.

### Governance

A network change begins in the `REQUESTED` state.

An independent eligible operator records an approval or rejection.

The stored procedure `apply_network_change()` allows an authorized operator to apply an approved change.

Database transactions ensure that the status update and audit record are committed together.

### Running the SQL

Save the SQL implementation as `cloud_networking.sql`.

Execute:

`psql -U postgres -d postgres -f cloud_networking.sql`

The script creates the `cloud_network` schema, database objects, triggers, sample records, stored procedures, and reports.

It assumes PostgreSQL 15 or later.

The demonstration script is designed for an isolated learning database. Production deployments should use dedicated database roles, restricted schema privileges, controlled migrations, and an explicit backup strategy.

## 14. Network Security Considerations

Routing and security are separate layers.

A valid route does not guarantee that traffic will be accepted.

| Security mechanism | Primary responsibility |
|---|---|
| Security groups | Resource-level traffic permissions |
| Network ACLs | Subnet-level traffic filtering |
| Firewalls | Network traffic inspection and enforcement |
| IAM | Authorization of cloud management operations |
| Private IP addressing | Internal resource addressing |
| NAT | Outbound address translation |
| Internet Gateway | Public network connectivity |
| Audit logging | Configuration and activity traceability |

A production environment should restrict management access, minimize public exposure, and monitor unexpected routing changes.

Sensitive application workloads should normally remain in private subnets unless public exposure is explicitly required.

NAT connectivity should be monitored because it can provide outbound access to external destinations.

## 15. Performance and Scalability

The implementations use different data structures according to their engineering goals.

| Implementation | Resource lookup | Route lookup |
|---|---|---|
| Python | Dictionary, average O(1) | O(R) |
| JavaScript | Map, average O(1) | O(R log R) in the current sorting implementation |
| C++17 | Map, O(log N) | O(R) |
| Java 17 | ConcurrentHashMap, average O(1) | O(R log R) in the current stream implementation |
| PostgreSQL | Indexed relational lookup | CIDR filtering and prefix ordering |

Here:

- N represents the number of registered resources.
- R represents the number of routes in a route table.

For high-volume routing systems, route lookup can be optimized with prefix tries, radix trees, caching, and precomputed routing structures.

Database indexes should reflect actual query patterns and data distribution.

Gateway health monitoring should also avoid excessive polling and should distinguish temporary failures from persistent outages.

## 16. Important Failure Scenarios

| Failure | Expected behavior |
|---|---|
| Invalid VPC CIDR | Reject configuration |
| Subnet outside VPC | Reject subnet |
| Overlapping subnets | Reject subnet |
| Missing route table | Reject subnet association |
| Missing gateway | Reject gateway route |
| Unavailable gateway | Deny evaluated path |
| NAT in private subnet | Reject NAT configuration during evaluation |
| NAT without internet route | Deny outbound traffic |
| No matching route | Deny traffic |
| Invalid source IP | Reject evaluation |
| Duplicate instance | Reject allocation |
| Unauthorized approval | Reject change |
| Applying unapproved change | Reject operation |

These failures represent configuration and routing problems rather than every possible network-layer failure.

Actual cloud environments must also consider DNS resolution, packet filtering, asymmetric routing, connection tracking, address translation limits, and service availability.

## 17. Important Technical Distinctions

The following concepts serve different purposes:

| Concept | Responsibility |
|---|---|
| VPC | Defines an isolated network boundary |
| Subnet | Divides the VPC address space |
| Route table | Determines packet forwarding paths |
| Internet Gateway | Provides VPC internet connectivity |
| NAT Gateway | Enables outbound connectivity for private resources |
| Local route | Supports internal VPC routing |
| Availability zone | Defines an infrastructure failure domain |
| Security group | Controls resource-level traffic |
| Network ACL | Controls subnet-level traffic |
| CIDR | Represents an IP network range |

An Internet Gateway and a NAT Gateway are not interchangeable.

A route table and a security group are not interchangeable.

A public subnet and a private subnet are distinguished by their effective routing configuration and associated network controls, not simply by their names.

## 18. Implementation Limitations

The five implementations are network configuration and routing models rather than complete cloud-provider control planes.

The following features are not fully implemented:

- IPv6 routing.
- Dynamic routing protocols such as BGP.
- VPN and Direct Connect connectivity.
- Transit gateways.
- DNS resolution and private hosted zones.
- Stateful firewall processing.
- Security group and network ACL evaluation.
- Actual packet forwarding.
- Provider API integration.
- Distributed configuration synchronization.
- Full production-grade concurrent transaction management.

The PostgreSQL implementation uses native CIDR and INET types, but its routing evaluation is a simplified model. Provider-specific behavior and network policy enforcement must be validated separately.

The JavaScript and Java implementations provide illustrative routing and management services, not distributed consensus or production configuration locking.

The C++ implementation uses IPv4 address ranges and linear route lookup rather than an optimized forwarding data structure.

These limitations define the boundary between a learning-oriented network control model and a fully operational cloud networking platform.
