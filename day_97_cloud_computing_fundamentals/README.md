# Cloud Computing Fundamentals: IaaS, PaaS and SaaS

## 1. Introduction

Cloud computing is a model for delivering computing resources and software services over a network. Organizations obtain computing capacity, storage, networking, application platforms and business software without necessarily purchasing and maintaining all the underlying infrastructure.

The three principal cloud service delivery models are:

- Infrastructure as a Service (IaaS)
- Platform as a Service (PaaS)
- Software as a Service (SaaS)

These models differ in the resources supplied by the provider, the degree of customer control, operational responsibilities and the technical knowledge required to manage the service.

The implementations in this project simulate cloud resource management, cost estimation, security evaluation, resource lifecycle operations and shared-responsibility management.

## 2. Cloud Computing Architecture

A cloud environment consists of several interconnected infrastructure and service layers.

| Layer | Function |
|---|---|
| Physical infrastructure | Servers, storage devices and networking equipment |
| Virtualization | Creates isolated virtual computing resources |
| Compute | Supplies processing capacity |
| Storage | Provides persistent data storage |
| Networking | Connects cloud resources and external systems |
| Operating system | Manages system resources and processes |
| Middleware | Provides application runtime and integration capabilities |
| Application | Implements business or technical functionality |
| Data | Stores and processes organizational information |

The service model determines which layers the provider manages and which remain under customer control.

## 3. Infrastructure as a Service (IaaS)

IaaS provides virtualized computing infrastructure through a cloud provider.

Customers can obtain:

- Virtual machines
- Virtual CPUs
- Memory
- Block storage
- Object storage
- Virtual networks
- Network security configurations
- Load-balancing capabilities

The customer controls the operating system, installed software and deployed applications, subject to the provider's service restrictions.

### Operational workflow

A typical IaaS workflow is:

Resource request → Capacity allocation → Virtual machine provisioning → Operating system configuration → Application deployment → Monitoring → Maintenance

### Responsibilities

The provider generally manages:

- Physical data centers
- Physical servers
- Physical networking
- Hypervisors
- Underlying virtualization infrastructure

The customer generally manages:

- Guest operating systems
- Operating system patches
- Installed applications
- Application data
- Guest-level access permissions
- Customer-controlled network configurations

### Practical example

An organization needs to host an internal web application.

It provisions a virtual machine with:

- 4 virtual CPUs
- 16 GB RAM
- 200 GB storage
- A selected operating system
- A configured virtual network

The organization installs and maintains the application and its operating system.

The provider maintains the physical infrastructure and virtualization environment.

### Advantages

- High infrastructure control
- Flexible resource allocation
- Support for customized operating systems
- Ability to deploy different application architectures
- Reduced need to purchase physical hardware

### Limitations

- Customer responsibility for operating system maintenance
- Infrastructure configuration complexity
- Security configuration requirements
- Potentially variable operating expenditure

## 4. Platform as a Service (PaaS)

PaaS provides a managed environment for application development, deployment and operation.

The provider manages the underlying infrastructure and platform components. Developers concentrate on application functionality and data.

Typical PaaS capabilities include:

- Application runtimes
- Managed databases
- Deployment environments
- Development frameworks
- Application hosting
- Automatic scaling
- Runtime monitoring
- Managed integration services

### Operational workflow

Application development → Source deployment → Runtime configuration → Platform execution → Monitoring → Application updates

### Responsibilities

The provider generally manages:

- Physical infrastructure
- Virtualization
- Operating systems
- Middleware
- Application runtimes
- Platform maintenance

The customer generally manages:

- Application source code
- Application configuration
- Application data
- Business logic
- Application-level authorization

Identity configuration and other security controls may involve both parties.

### Practical example

A software development team develops a web application.

Instead of configuring virtual machines, installing operating systems and maintaining application servers, the team deploys the application to a managed runtime.

The platform provider maintains the runtime environment while the development team maintains the application.

### Advantages

- Reduced infrastructure administration
- Faster application deployment
- Managed runtime environments
- Simplified application scaling
- Integrated development and deployment capabilities

### Limitations

- Less control over underlying infrastructure
- Platform-specific restrictions
- Potential vendor dependence
- Runtime compatibility considerations
- Possible migration complexity

## 5. Software as a Service (SaaS)

SaaS provides complete software applications through a network.

Customers access the software through a browser, desktop application or supported interface.

Typical services include:

- Enterprise email
- Customer relationship management
- Document management
- Collaboration applications
- Enterprise resource planning
- Project management software

### Operational workflow

Subscription → Account creation → Identity configuration → Application access → Data management → Subscription administration

### Responsibilities

The provider generally manages:

- Physical infrastructure
- Virtualization
- Operating systems
- Middleware
- Application hosting
- Application updates
- Application availability mechanisms

The customer remains responsible for its use of the application, including:

- User account administration
- Access permissions
- Data classification
- Appropriate data handling
- Authentication settings
- Compliance with organizational policies

The precise division depends on the service agreement and configuration.

### Practical example

An organization subscribes to an enterprise email service.

Employees access their mailboxes through a browser or mobile application.

The provider operates the software infrastructure. The organization administers employee accounts, access permissions and its information-handling policies.

### Advantages

- Minimal infrastructure administration
- Rapid service adoption
- Centralized application updates
- Subscription-based access
- Accessibility from supported devices

### Limitations

- Limited control over application internals
- Dependence on provider availability
- Data portability concerns
- Subscription costs
- Integration and customization restrictions

## 6. Comparison of IaaS, PaaS and SaaS

| Characteristic | IaaS | PaaS | SaaS |
|---|---|---|---|
| Full form | Infrastructure as a Service | Platform as a Service | Software as a Service |
| Primary offering | Virtual infrastructure | Application platform | Complete application |
| Customer control | High | Medium | Low |
| Infrastructure management | Provider | Provider | Provider |
| Operating system management | Customer | Provider | Provider |
| Middleware management | Customer | Provider | Provider |
| Application management | Customer | Customer | Provider |
| Data responsibility | Customer | Customer | Shared |
| Primary users | Infrastructure teams | Developers | End users |
| Main purpose | Infrastructure hosting | Application development | Software consumption |
| Management effort | Higher | Medium | Lower |

The table represents common service-model boundaries. Actual responsibility assignments depend on the cloud provider, service configuration and contract.

## 7. Shared Responsibility Model

Cloud security is not transferred entirely to the provider when an organization adopts cloud services.

The shared responsibility model identifies which security and operational activities belong to the provider and which belong to the customer.

### Responsibility by service model

| Component | IaaS | PaaS | SaaS |
|---|---|---|---|
| Physical data center | Provider | Provider | Provider |
| Physical network | Provider | Provider | Provider |
| Virtualization | Provider | Provider | Provider |
| Operating system | Customer | Provider | Provider |
| Middleware | Customer | Provider | Provider |
| Application runtime | Customer | Provider | Provider |
| Application | Customer | Customer | Provider |
| Data protection | Customer | Customer | Shared |
| Identity configuration | Customer | Shared | Shared |

### Important security controls

**Identity and access management**

- Use role-based access control.
- Apply least-privilege permissions.
- Enable multi-factor authentication.
- Remove unnecessary accounts.
- Review access periodically.

**Data protection**

- Encrypt sensitive data.
- Protect encryption keys.
- Maintain appropriate backups.
- Apply data retention policies.
- Control data sharing.

**Network security**

- Restrict unnecessary public access.
- Apply network segmentation.
- Monitor inbound and outbound traffic.
- Review firewall configurations.

**Monitoring**

- Maintain audit records.
- Monitor unusual access.
- Track resource utilization.
- Identify failed security controls.
- Investigate unexpected resource changes.

## 8. Cloud Resource Lifecycle

Cloud resources pass through a defined operational lifecycle.

The implementations use the following states:

| State | Meaning |
|---|---|
| REQUESTED | Resource request has been received |
| PROVISIONING | Resource allocation is underway |
| RUNNING | Resource is operational |
| STOPPED | Resource is temporarily inactive |
| FAILED | Provisioning or operation has failed |
| TERMINATED | Resource has been permanently removed from service |

The permitted transitions are:

REQUESTED → PROVISIONING → RUNNING

REQUESTED → FAILED

PROVISIONING → FAILED

RUNNING → STOPPED

RUNNING → TERMINATED

RUNNING → FAILED

STOPPED → RUNNING

STOPPED → TERMINATED

STOPPED → FAILED

FAILED → TERMINATED

TERMINATED is a final state.

This prevents invalid operations, such as restarting a terminated resource.

## 9. Cloud Cost Management

Cloud services frequently use consumption-based pricing.

A simplified cost model considers:

- CPU allocation
- Memory allocation
- Storage allocation
- Operating duration
- Service-specific pricing

The project uses the following calculation:

\[
C_{\text{compute}} =
N_{\text{CPU}} \times R_{\text{CPU}} \times H
\]

\[
C_{\text{memory}} =
M_{\text{GB}} \times R_{\text{memory}} \times H
\]

\[
C_{\text{storage}} =
S_{\text{GB}} \times R_{\text{storage}}
\]

Total estimated monthly expenditure:

\[
C_{\text{total}} =
C_{\text{compute}} +
C_{\text{memory}} +
C_{\text{storage}}
\]

Where:

- \(N_{\text{CPU}}\) represents allocated virtual CPUs.
- \(R_{\text{CPU}}\) represents the hourly CPU rate.
- \(M_{\text{GB}}\) represents allocated memory.
- \(R_{\text{memory}}\) represents the hourly memory rate.
- \(S_{\text{GB}}\) represents allocated storage.
- \(R_{\text{storage}}\) represents the monthly storage rate.
- \(H\) represents monthly operating hours.

These are illustrative pricing formulas, not universal cloud-provider billing rules.

Actual bills may also include:

- Network data transfer
- Reserved capacity
- Requests and transactions
- Managed database charges
- Backup storage
- Licensing
- Support subscriptions
- Taxes

### Budget governance

The implementations evaluate estimated expenditure before provisioning.

A resource request is rejected when it would exceed the configured budget.

This provides an application-level budget control. Production environments should also account for concurrent requests, asynchronous billing changes, pricing revisions and provider-specific billing records.

## 10. Cloud Capacity Management

Capacity management prevents resource allocation from exceeding available infrastructure limits.

The project evaluates:

- Total allocated CPU
- Total allocated memory
- Projected monthly expenditure

A provisioning operation must satisfy all configured capacity constraints.

For example:

| Resource | Requested capacity |
|---|---:|
| Virtual machine 1 | 4 CPU, 16 GB RAM |
| Application platform | 2 CPU, 8 GB RAM |
| Business application | 1 CPU, 4 GB RAM |
| Total | 7 CPU, 28 GB RAM |

Capacity allocation and actual utilization are different concepts.

Allocated capacity describes the resources reserved for a service. Utilization measures the proportion currently being consumed.

## 11. Implementation Architecture

The five source files provide different engineering perspectives on the same cloud computing domain.

### Python: Cloud resource simulation

The Python implementation uses:

- Enumerations for cloud models and resource states
- Dataclasses for resource configuration
- Dictionaries for resource inventory
- Classes for provider operations
- Exceptions for invalid operations
- A responsibility matrix
- A cost calculation engine
- JSON reporting
- Assertions for functional validation

The `CloudProvider` class manages resource provisioning, starting, stopping and termination.

The `CloudCostCalculator` calculates monthly expenditure.

The `ResponsibilityMatrix` describes provider and customer responsibilities.

The simulator uses an in-memory resource inventory. It does not communicate with an actual cloud provider.

### JavaScript: Event-driven cloud platform

The JavaScript implementation uses Node.js standard-library capabilities.

Its principal components are:

| Component | Responsibility |
|---|---|
| CloudResource | Resource configuration and state |
| CloudPlatform | Resource lifecycle and event management |
| CostEngine | Cost calculations |
| SecurityPolicy | Security evaluation |
| ServiceCatalog | Service model classification |
| ResponsibilityMatrix | Responsibility allocation |

The platform extends `EventEmitter`.

Resource operations publish events such as:

- `resource:provisioning`
- `resource:running`
- `resource:stopped`
- `resource:started`
- `resource:terminated`
- `resource:failed`

Asynchronous provisioning demonstrates how a cloud management application can respond to resource allocation events.

The report is stored in JSON format.

### C++17: Capacity and governance engine

The C++ implementation focuses on resource allocation and capacity constraints.

It uses:

- Enumerations for service models and lifecycle states
- Structures for resource specifications
- Classes for cloud engine operations
- STL maps for resource storage
- Vectors for responsibility rules
- Exceptions for policy violations
- Explicit capacity calculations

The engine checks CPU capacity, memory capacity and monthly expenditure before provisioning.

It also evaluates encryption, MFA, backup and public-access settings.

The use of `std::map` provides logarithmic resource lookup, insertion and removal.

### Java 17: Enterprise cloud governance

The Java implementation uses explicit domain models and service-layer separation.

Its principal components include:

- `CloudResource`
- `CloudRepository`
- `CloudGovernanceService`
- `StandardCostPolicy`
- `SecurityPolicy`
- `ResponsibilityPolicy`

Java records represent immutable specifications, pricing, regions, audit events and security findings.

The resource lifecycle uses validated state transitions.

The governance service checks budget, capacity and security requirements before provisioning.

The audit mechanism records administrative operations and their actors.

The design separates domain validation from resource management and policy evaluation.

### PostgreSQL: Relational cloud management

The PostgreSQL implementation provides persistent relational structures.

Its principal entities are:

| Table | Purpose |
|---|---|
| cloud_providers | Provider registration |
| cloud_regions | Geographical cloud regions |
| customers | Customer accounts |
| tenants | Organizational service boundaries |
| cloud_services | IaaS, PaaS and SaaS catalog |
| responsibility_rules | Shared responsibility records |
| service_pricing | Service pricing |
| cloud_resources | Provisioned resources |
| resource_tags | Resource classification |
| security_assessments | Security assessment history |
| resource_usage | Resource monitoring |
| cloud_audit_events | Administrative audit records |

Primary keys identify records. Foreign keys preserve relationships. Unique constraints prevent duplicate provider, tenant and service registrations.

Check constraints validate resource capacities, prices and usage measurements.

Indexes support common tenant, resource, region, usage and audit queries.

The database also implements:

- SQL functions for cost calculation
- Procedures for resource provisioning
- Triggers for lifecycle validation
- Automatic audit-event insertion
- Views for cost and security reporting
- CTE-based aggregation
- Transactions for consistent sample-data insertion

The provisioning procedure locks the tenant record while checking the budget. This helps serialize provisioning requests for the same tenant.

## 12. Relational Data Architecture

The principal relationships are:

Cloud Provider

→ Cloud Regions

→ Cloud Services

→ Service Pricing

→ Customers

→ Tenants

→ Cloud Resources

→ Resource Tags

→ Resource Usage

→ Security Assessments

→ Audit Events

Responsibility rules are associated with service models rather than individual resource instances.

This separates general service-model governance from resource-specific operational information.

## 13. Validation and Failure Handling

Cloud management systems must reject invalid operations before resources are allocated.

The project includes the following validation categories:

| Validation | Purpose |
|---|---|
| Resource identity | Prevent missing or duplicate identifiers |
| Service classification | Reject unsupported service models |
| CPU limits | Prevent invalid allocations |
| Memory limits | Prevent invalid allocations |
| Storage limits | Prevent invalid storage requests |
| Operating hours | Restrict monthly usage values |
| Pricing validation | Reject negative or non-finite rates |
| Budget evaluation | Prevent budget overruns |
| Capacity evaluation | Prevent allocation beyond configured limits |
| Security assessment | Identify missing controls |
| Lifecycle validation | Reject invalid state transitions |
| Database integrity | Preserve valid relationships |

A production system should distinguish between provisioning failures, policy rejections, provider outages, network timeouts and billing failures.

Failed operations should generate appropriate audit records without exposing credentials or sensitive configuration information.

## 14. Performance Considerations

Cloud resource management involves repeated inventory, billing and monitoring operations.

The implementations use data structures appropriate to their execution environments.

| Implementation | Main data structure | Typical lookup complexity |
|---|---|---|
| Python | Dictionary | Average O(1) |
| JavaScript | Map | Average O(1) |
| C++17 | std::map | O(log n) |
| Java 17 | HashMap | Average O(1) |
| PostgreSQL | Indexed relational tables | Depends on query plan |

For large deployments, resource aggregation should be performed using indexed database queries rather than repeatedly calculating the complete inventory in application memory.

Monitoring data may require partitioning by date or tenant.

Historical billing information should be stored separately from current resource configuration so that pricing changes do not rewrite previous financial records.

## 15. Security and Production Considerations

The examples are educational simulations. They do not provision actual infrastructure or establish a complete production security boundary.

A production cloud management platform should implement:

- Strong authentication
- Role-based access control
- Multi-factor authentication
- Secure credential storage
- Encryption in transit
- Encryption at rest
- Network segmentation
- Immutable or protected audit records
- Backup and recovery procedures
- Resource quotas
- Budget alerts
- Continuous monitoring
- Disaster recovery planning
- API request validation
- Rate limiting
- Secure secrets management

Administrative permissions should follow the principle of least privilege.

Customer tenants should be isolated so that one tenant cannot access another tenant's resources or billing information.

Resource provisioning should use idempotency keys and durable operation records to prevent duplicate resources after retries.

Financial enforcement should consider concurrent provisioning, asynchronous resource creation and actual provider billing data.

## 16. Cloud Computing Use Cases

| Use case | Suitable model | Reason |
|---|---|---|
| Hosting a customized virtual machine | IaaS | Requires operating system control |
| Building and deploying a web application | PaaS | Requires a managed application runtime |
| Enterprise email | SaaS | Requires a ready-to-use application |
| Managed application database | PaaS | Database operations are managed by the provider |
| Enterprise CRM | SaaS | Complete business application is consumed |
| Custom network architecture | IaaS | Requires infrastructure-level configuration |
| Rapid application deployment | PaaS | Reduces platform administration |

The most appropriate model depends on the required level of control, operational capability, security requirements, budget and application architecture.

## 17. Practical Learning Outcomes

The project demonstrates the technical differences between cloud infrastructure, managed application platforms and complete software services.

It also connects service-model classification to practical cloud operations:

- Infrastructure allocation
- Application deployment
- Resource lifecycle management
- Consumption-based pricing
- Security responsibility
- Capacity planning
- Budget governance
- Relational data management
- Operational auditing

The central architectural distinction is that IaaS supplies infrastructure, PaaS supplies an application platform, and SaaS supplies a complete software application. Each model changes the boundary between provider-managed services and customer-managed responsibilities.
