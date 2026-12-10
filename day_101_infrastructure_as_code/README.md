# Infrastructure as Code: Terraform and Declarative Infrastructure

## 1. Infrastructure as Code

Infrastructure as Code (IaC) is the practice of defining, provisioning, configuring, and managing computing infrastructure through machine-readable configuration files.

Traditional infrastructure management frequently relies on manual operations through cloud consoles, command-line utilities, and administrative interfaces. These operations can produce inconsistent environments, undocumented configuration changes, and difficulties in reproducing deployments.

IaC represents infrastructure as configuration that can be version-controlled, reviewed, validated, tested, and deployed through repeatable workflows.

The central principle is that infrastructure is described through its desired configuration rather than through a sequence of manual provisioning instructions.

### 1.1 Declarative infrastructure

A declarative infrastructure model describes the resources and their required properties.

For example, an application infrastructure specification may require:

- One virtual private network.
- One security group.
- Two compute instances.
- One managed PostgreSQL database.
- One encrypted object-storage bucket.

The infrastructure engine determines which operations are necessary to achieve the declared configuration.

Declarative configuration separates the desired infrastructure from the individual operations needed to create it.

### 1.2 Imperative and declarative approaches

| Characteristic | Imperative approach | Declarative approach |
|---|---|---|
| Primary concern | How to perform an operation | What state must exist |
| Execution | Explicit commands | Desired-state reconciliation |
| Change management | Operation-oriented | State-oriented |
| Dependency management | Often manually sequenced | Dependency graph |
| Repeated execution | May repeat operations | Usually idempotent |
| Drift detection | Requires additional mechanisms | Supported by infrastructure state and refresh operations |
| Example | Create a network, then create a server | Declare a network and a server |

Terraform follows a declarative infrastructure model.

## 2. Terraform Architecture

<AsyncImage query="HashiCorp Terraform infrastructure as code architecture workflow configuration plan apply providers state diagram" aspectRatio="16:9" width="100%" />

Terraform is an infrastructure provisioning and management tool developed by HashiCorp.

It interprets configuration files, evaluates dependencies, calculates proposed changes, interacts with infrastructure providers, and maintains a representation of managed infrastructure through state.

### 2.1 Core components

| Component | Responsibility |
|---|---|
| Terraform CLI | Executes Terraform commands |
| HCL | Defines infrastructure configuration |
| Provider | Communicates with an infrastructure platform |
| Resource | Represents a managed infrastructure object |
| Data source | Reads information about existing infrastructure |
| Variable | Supplies configurable input |
| Output | Exposes computed configuration values |
| Module | Groups reusable infrastructure configuration |
| State | Records Terraform-managed infrastructure |
| Backend | Stores infrastructure state |
| Dependency graph | Determines resource relationships |
| Plan | Describes proposed infrastructure changes |

### 2.2 Terraform execution architecture

The normal Terraform workflow is:

Configuration files → Initialization → Validation → Planning → Review → Application → State update.

Each stage performs a distinct function.

**Initialization**

`terraform init` initializes the working directory, retrieves required providers and modules, and configures the backend.

**Validation**

`terraform validate` checks whether the configuration is syntactically and structurally valid.

**Planning**

`terraform plan` compares the desired configuration with the current infrastructure information and recorded state.

**Application**

`terraform apply` executes the approved infrastructure changes.

**Destruction**

`terraform destroy` plans and executes the removal of managed resources.

Destruction is a potentially disruptive operation and requires appropriate access controls and review.

## 3. Terraform Configuration Language

Terraform uses HashiCorp Configuration Language (HCL).

HCL represents infrastructure through resource blocks, variables, outputs, modules, and other configuration constructs.

### 3.1 Resource declaration

A resource describes an infrastructure object managed by Terraform.

Example:

    resource "aws_instance" "application" {
      ami           = "ami-0123456789abcdef0"
      instance_type = "t3.medium"

      tags = {
        Name        = "production-application"
        Environment = "production"
      }
    }

The declaration identifies the resource type, local resource name, and desired properties.

The local address of this resource is:

`aws_instance.application`

The address is used to identify the resource within the Terraform configuration and state.

The actual cloud resource identifier is assigned by the provider.

### 3.2 Input variables

Variables separate reusable configuration from environment-specific values.

Example:

    variable "region" {
      description = "AWS deployment region"
      type        = string
      default     = "ap-south-1"
    }

    variable "instance_type" {
      type    = string
      default = "t3.medium"

      validation {
        condition = contains(
          ["t3.micro", "t3.small", "t3.medium"],
          var.instance_type
        )

        error_message = "Unsupported instance type."
      }
    }

Variables support type checking, validation, and controlled customization.

Sensitive values should not be treated as secure merely because a variable is marked sensitive. Credentials and passwords require appropriate secret-management mechanisms.

### 3.3 Providers

Providers are plugins that allow Terraform to communicate with infrastructure platforms.

Example:

    terraform {
      required_version = ">= 1.10.0, < 2.0.0"

      required_providers {
        aws = {
          source  = "hashicorp/aws"
          version = "~> 5.80"
        }
      }
    }

    provider "aws" {
      region = var.region
    }

Provider configuration defines the infrastructure platform and the provider version.

Version constraints improve reproducibility. The dependency lock file, `.terraform.lock.hcl`, records selected provider versions and checksums.

### 3.4 Outputs

Outputs expose values produced by infrastructure configuration.

Example:

    output "instance_id" {
      description = "Application server identifier"
      value       = aws_instance.application.id
    }

Outputs can be consumed by operators, deployment workflows, and other Terraform modules.

Sensitive outputs must be handled carefully because output values can be represented in state.

## 4. Terraform Resource Lifecycle

A Terraform resource passes through a lifecycle managed by configuration, planning, provider operations, and state updates.

<AsyncImage query="Terraform resource lifecycle create update replace destroy infrastructure diagram" aspectRatio="16:9" width="100%"/>

### 4.1 Create

A resource is created when it exists in the desired configuration but does not exist in the managed infrastructure state.

Example:

A new application server is declared in an HCL configuration.

Terraform identifies the resource as requiring creation and includes the operation in the execution plan.

### 4.2 Update

An update occurs when an existing resource requires a property modification that its provider supports without replacing the resource.

Examples include:

- Updating supported instance metadata.
- Modifying supported security-group rules.
- Changing certain storage settings.

The exact behavior depends on the resource provider and the property being modified.

### 4.3 Replace

Some resource properties cannot be changed in place.

Terraform may therefore propose destroying and recreating the resource.

Replacement can cause:

- Service interruption.
- New resource identifiers.
- Data loss if storage is not protected.
- Changes in dependent resources.

The plan must be reviewed for replacement operations.

### 4.4 Delete

A resource is normally scheduled for deletion when it is removed from the desired configuration while remaining under Terraform management.

Resource lifecycle settings, dependencies, provider capabilities, and state operations influence the actual behavior.

### 4.5 Resource lifecycle management

Terraform provides lifecycle configuration options such as:

- `create_before_destroy`
- `prevent_destroy`
- `ignore_changes`
- `replace_triggered_by`

These options influence resource lifecycle behavior.

They do not replace the need for backups, access controls, deployment review, or recovery planning.

## 5. Declarative Dependency Graphs

Infrastructure resources often depend on other resources.

For example, an application server requires a network and an appropriate security group.

The database also requires network infrastructure.

A simplified dependency model is:

    Network
       |
       +------ Security Group
       |            |
       |            +------ Application Server
       |
       +------------------- Database

Terraform constructs a directed dependency graph.

A dependency relationship determines the required ordering of infrastructure operations.

### 5.1 Implicit dependencies

Terraform automatically identifies dependencies when one resource references another resource's attributes.

Example:

    resource "aws_instance" "application" {
      ami           = var.ami
      instance_type = var.instance_type

      subnet_id = aws_subnet.application.id
    }

The reference to `aws_subnet.application.id` establishes an implicit dependency.

### 5.2 Explicit dependencies

The `depends_on` argument declares a dependency when the relationship cannot be established through an attribute reference.

Example:

    resource "aws_instance" "application" {
      ami           = var.ami
      instance_type = var.instance_type

      depends_on = [
        aws_security_group.application
      ]
    }

Explicit dependencies should be used only when necessary.

Excessive dependencies reduce the opportunities for Terraform to perform independent operations concurrently.

### 5.3 Dependency cycles

A dependency cycle occurs when resources depend on one another in a way that prevents a valid deployment order.

For example:

    A depends on B
    B depends on C
    C depends on A

Such a configuration cannot be resolved through ordinary topological ordering.

The Python, JavaScript, C++17, and Java 17 implementations detect cycles before deployment.

The PostgreSQL implementation prevents direct self-dependencies and duplicate dependency relationships. Complete multi-resource cycle validation requires a recursive graph-validation procedure or application-level graph processing.

## 6. Terraform State Management

Terraform state is a critical component of infrastructure management.

It maintains the relationship between Terraform resource addresses and real infrastructure objects.

### 6.1 Purpose of state

State supports:

- Resource identification.
- Resource attribute tracking.
- Dependency resolution.
- Infrastructure planning.
- Change detection.
- Resource lifecycle operations.
- Mapping configuration to provider-managed objects.

A simplified state representation contains:

| Field | Purpose |
|---|---|
| Resource address | Identifies the configured resource |
| Resource identifier | Identifies the actual provider resource |
| Resource attributes | Stores tracked properties |
| Lineage | Identifies the state history |
| Serial number | Represents state revision progression |
| Provider information | Identifies the resource provider |

Terraform state is not simply a copy of the HCL configuration.

It represents Terraform's recorded knowledge of managed infrastructure.

### 6.2 Local state

The default Terraform backend uses a local state file.

The primary file is generally:

`terraform.tfstate`

Local state is suitable for isolated learning environments but creates difficulties for collaborative deployments.

Problems include:

- Accidental file deletion.
- Concurrent modification.
- Inconsistent team state.
- Unauthorized access.
- Inadequate recovery arrangements.

### 6.3 Remote state

A remote backend stores state outside the local working directory.

Common backend types include:

- Amazon S3.
- Azure Blob Storage.
- Google Cloud Storage.
- HCP Terraform.

A remote backend supports centralized state management.

Backend capabilities differ. State locking must be explicitly supported and configured where required.

### 6.4 State locking

State locking prevents multiple Terraform operations from modifying the same state concurrently when the selected backend supports locking.

A deployment should not proceed against a state that is already being modified by another process.

Locking reduces race conditions and conflicting infrastructure updates.

### 6.5 State security

State may contain sensitive infrastructure information.

Security measures include:

- Encryption at rest.
- Encrypted network transport.
- Restricted read and write permissions.
- State versioning.
- Access auditing.
- Backup and recovery procedures.
- Separation of production and development state.
- Controlled access to state outputs.

Sensitive configuration values should not be embedded directly in source repositories.

## 7. Infrastructure Planning and Drift Detection

### 7.1 Infrastructure planning

Terraform planning determines the difference between desired infrastructure and the infrastructure represented by the current state and provider information.

The principal change categories are:

| Operation | Meaning |
|---|---|
| Create | Provision a missing resource |
| Update | Modify an existing resource |
| Replace | Recreate a resource |
| Delete | Remove a managed resource |
| No change | No operation is necessary |

A plan is an execution proposal, not proof that the deployment will succeed.

Infrastructure conditions can change between planning and application.

### 7.2 Drift

Infrastructure drift occurs when actual infrastructure differs from the configuration or state expected by Terraform.

Examples include:

- An administrator manually modifies a security group.
- An instance is deleted outside Terraform.
- A storage bucket's configuration is changed through a cloud console.
- Encryption settings are modified outside the deployment workflow.

Drift can cause configuration inconsistencies and security problems.

### 7.3 Drift detection process

    Desired Configuration
             |
             v
       Terraform Plan
             |
             v
       Refresh Information
             |
             v
       Compare Actual State
             |
       +-----+-----+
       |           |
     In Sync     Drift
       |           |
       v           v
      No       Review Changes
      Action        |
                    v
              Reconciliation

Terraform can identify differences during planning.

A refresh-only plan can be used to inspect and reconcile changes in recorded state without proposing normal configuration changes.

The infrastructure owner must determine whether the actual infrastructure or the declared configuration represents the intended result.

## 8. Terraform Modules and Reusability

A Terraform module is a collection of configuration files grouped into a reusable infrastructure unit.

Modules improve maintainability and consistency.

Example directory structure:

    production-platform/
    |
    +-- main.tf
    +-- variables.tf
    +-- outputs.tf
    +-- versions.tf
    +-- terraform.tfvars
    |
    +-- modules/
        |
        +-- network/
        |   +-- main.tf
        |   +-- variables.tf
        |   +-- outputs.tf
        |
        +-- compute/
        |   +-- main.tf
        |   +-- variables.tf
        |   +-- outputs.tf
        |
        +-- database/
            +-- main.tf
            +-- variables.tf
            +-- outputs.tf

### 8.1 Root module

The root module is the primary configuration directory from which Terraform commands are executed.

It can invoke child modules.

### 8.2 Child modules

Child modules group related resources.

Examples include:

- Virtual private cloud module.
- Application server module.
- Database module.
- Monitoring module.
- Storage module.

### 8.3 Module inputs and outputs

Modules expose inputs through variables and outputs through output blocks.

This creates defined interfaces between infrastructure components.

### 8.4 Module versioning

Reusable modules should use controlled versions.

Unrestricted module upgrades can introduce configuration changes that affect infrastructure behavior.

Module version constraints, source references, testing, and controlled upgrades support predictable deployments.

## 9. Terraform Workspaces and Environments

Infrastructure environments commonly include:

- Development.
- Testing.
- Staging.
- Production.

Each environment may require different values for:

- Region.
- Compute capacity.
- Network configuration.
- Database capacity.
- Access policies.
- Monitoring.
- Backup retention.

Terraform workspaces provide separate state instances for a configuration.

Workspaces do not automatically create complete security or environment isolation.

Separate root configurations and backend configurations may be more appropriate when environments require different access controls, provider configurations, deployment permissions, or lifecycle policies.

The PostgreSQL implementation models environments explicitly and associates them with projects and state records.

## 10. Infrastructure Governance and Security

Infrastructure governance establishes rules that infrastructure configurations and deployment operations must satisfy.

Typical governance controls include:

| Control | Purpose |
|---|---|
| Encryption enforcement | Protect stored information |
| Region restrictions | Enforce deployment-location requirements |
| Network restrictions | Limit exposed services |
| Identity and access management | Control provisioning permissions |
| Resource limits | Prevent unauthorized resource expansion |
| Cost controls | Restrict infrastructure expenditure |
| Mandatory tagging | Improve ownership and inventory |
| Deployment approval | Control sensitive changes |
| Audit logging | Record infrastructure operations |

### 10.1 Policy as Code

Policy as Code represents governance requirements through machine-evaluable rules.

Policies can inspect infrastructure configuration before provisioning.

Examples include:

- Storage must be encrypted.
- Public storage must be prohibited.
- Compute instances must use approved regions.
- Database resources must use approved engines.
- Resource configurations must include ownership information.

Policy enforcement can be implemented through Terraform-compatible policy frameworks and CI/CD validation stages.

### 10.2 Secrets management

Credentials and other sensitive values must not be committed to infrastructure repositories.

Appropriate mechanisms include:

- Cloud secret managers.
- Secure CI/CD variables.
- Short-lived credentials.
- Workload identities.
- Environment-specific access policies.

Terraform state and execution logs must also be treated as potentially sensitive.

### 10.3 Least privilege

Infrastructure deployment identities should have only the permissions necessary for their assigned operations.

Development deployment permissions should not automatically grant production administration access.

Production access should be controlled through role separation, authentication, approval, and audit mechanisms.

## 11. Python Implementation

The Python implementation provides a simulated declarative infrastructure management engine.

It uses standard-library components and separates resource definitions, configuration validation, infrastructure state, provider operations, and deployment planning.

### 11.1 Domain model

The `Resource` dataclass represents an infrastructure object.

It contains:

- Resource name.
- Resource type.
- Desired properties.
- Dependencies.
- Immutable properties.

The `ResourceType` enum restricts supported resource categories.

`PlannedChange` represents an operation identified during planning.

`InfrastructureState` maintains the recorded state.

### 11.2 Configuration validation

`InfrastructureConfiguration` checks:

- Resource names.
- Duplicate resource declarations.
- Missing dependencies.
- Self-dependencies.
- Circular dependencies.

The dependency graph is processed through depth-first search.

The resulting topological ordering places dependencies before dependent resources.

For a graph containing \(V\) vertices and \(E\) dependency edges, the expected graph traversal complexity is:

\[
O(V+E)
\]

### 11.3 Infrastructure provider

`InfrastructureProvider` simulates provider operations.

Its methods support:

- `create`
- `update`
- `delete`
- `inspect`
- `inject_drift`

The provider maintains a separate representation of actual infrastructure.

This distinction allows the implementation to demonstrate differences between recorded state and actual resource properties.

### 11.4 Planning engine

`InfrastructureEngine.plan()` compares configuration with recorded state.

It identifies creation, update, replacement, deletion, and no-operation cases.

Immutable properties determine whether a resource requires replacement.

### 11.5 State persistence

The implementation saves state as JSON.

It uses a temporary file and atomic replacement to reduce the possibility of a partially written state document.

This is a local demonstration mechanism rather than a replacement for Terraform's remote state backend and locking system.

### 11.6 Testing and execution

Run the implementation using:

- `python infrastructure.py`
- `python infrastructure.py --tests`

The tests verify:

- Dependency ordering.
- Initial provisioning.
- Idempotency.
- Drift detection.
- Drift reconciliation.
- Circular dependency rejection.

The simulated provider does not communicate with a real cloud platform.

## 12. JavaScript Implementation

The JavaScript implementation emphasizes asynchronous execution and event-driven infrastructure operations.

It uses Node.js built-in modules without third-party dependencies.

### 12.1 Configuration and validation

The `Configuration` class validates resource definitions and resolves their dependencies.

JavaScript `Map` structures provide resource indexing.

`Set` structures track visited nodes during graph traversal.

Immutable configuration objects reduce accidental modifications during deployment.

### 12.2 Event-driven execution

The implementation extends Node.js `EventEmitter`.

Deployment events include:

| Event | Meaning |
|---|---|
| `deployment.started` | Deployment execution begins |
| `deployment.resource.completed` | A resource operation finishes |
| `deployment.completed` | Deployment finishes |
| `deployment.failed` | Deployment encounters an error |
| `resource.created` | Provider creates a resource |
| `resource.updated` | Provider updates a resource |
| `resource.deleted` | Provider deletes a resource |
| `resource.drifted` | Simulated drift is introduced |

Events allow monitoring and other application components to respond to deployment activity.

### 12.3 Asynchronous provider operations

Provider operations use JavaScript `async` and `await`.

This structure is appropriate for real infrastructure APIs, where network requests may take considerable time.

The `withRetry()` method provides bounded retry attempts for failed operations.

In a production implementation, retry logic should distinguish transient failures from permanent failures and use provider-specific idempotency mechanisms.

### 12.4 Policy evaluation

`PolicyEngine` evaluates configuration against infrastructure rules.

The implemented rules include:

- Approved deployment regions.
- Mandatory database encryption.
- Mandatory storage encryption.
- Prohibition of public storage.
- Maximum compute-resource count.

Policy evaluation occurs before deployment.

### 12.5 Deployment locking

The deployment engine maintains an execution lock to prevent overlapping operations within the same engine instance.

This is an in-process control.

It does not provide distributed locking across multiple servers or deployment processes.

### 12.6 Execution

Run:

- `node infrastructure.js`
- `node infrastructure.js --test`

The tests exercise deployment, event generation, drift detection, policy evaluation, and idempotency.

## 13. C++17 Implementation

The C++17 implementation emphasizes explicit domain modeling, deterministic resource processing, and infrastructure governance.

### 13.1 Domain structures

The implementation defines:

- `Resource`
- `StateEntry`
- `Change`
- `Configuration`
- `InfrastructureProvider`
- `InfrastructureEngine`
- `PolicyEngine`

Enumerations represent resource types, operations, and resource status.

The `Properties` alias uses an ordered STL map.

### 13.2 Dependency resolution

The configuration engine uses depth-first traversal.

A three-state visitation model distinguishes:

- Unvisited resources.
- Resources currently being processed.
- Completed resources.

Encountering a resource that is already active identifies a dependency cycle.

### 13.3 Change planning

The planning engine compares the desired properties with recorded state.

The implementation identifies whether changed properties require an update or replacement.

A `std::map` provides predictable resource lookup and deterministic traversal.

Lookup and insertion generally have logarithmic complexity.

### 13.4 Policy evaluation

The C++ policy engine checks:

- Authorized cloud regions.
- Database encryption.
- Storage encryption.
- Public-storage restrictions.
- Maximum compute count.

A deployment is rejected when mandatory policy conditions fail.

### 13.5 Provider abstraction

`InfrastructureProvider` represents the provider boundary.

A production provider would replace its local data structures with cloud API calls, authentication, response validation, rate-limit handling, and infrastructure-specific error handling.

### 13.6 Compilation and execution

Compile using:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic infrastructure.cpp -o infrastructure`

Execute:

`./infrastructure`

Execute the built-in assertions:

`./infrastructure --test`

The implementation uses no external C++ libraries.

## 14. Java 17 Implementation

The Java implementation presents an enterprise-oriented infrastructure governance model.

It emphasizes strongly typed resource definitions, immutable records, policy interfaces, provider abstraction, and deployment approval.

### 14.1 Records and immutable data

Java records model:

- `Resource`
- `StateEntry`
- `PlannedChange`
- `PolicyViolation`

Record constructors validate input and create immutable collection copies.

This reduces unintended changes to infrastructure definitions during execution.

### 14.2 Provider interface

`InfrastructureProvider` defines the contract for infrastructure operations.

The `LocalProvider` class implements the interface using in-memory state.

A real provider implementation would integrate with cloud APIs while preserving the same application-level contract.

### 14.3 Governance interfaces

`GovernanceRule` provides a common interface for infrastructure policy evaluation.

`SecurityPolicy` implements the interface.

This allows multiple governance rules to be evaluated independently.

The architecture can support separate policies for encryption, regional restrictions, public access, and resource quotas.

### 14.4 Deployment state transitions

The implementation uses the following states:

    PLANNED
       |
       v
    APPROVED
       |
       v
    APPLYING
       |
       +------> APPLIED
       |
       +------> FAILED

Production deployments require an explicit approval operation.

A production deployment cannot proceed without satisfying the approval condition.

### 14.5 Error handling

Custom exceptions distinguish infrastructure errors from deployment failures.

The deployment service changes its state to `FAILED` when a provider operation fails.

A production implementation would also require persistent deployment records, remote locking, recovery handling, and rollback or forward-recovery procedures.

### 14.6 Compilation and execution

Compile:

`javac --release 17 InfrastructureGovernance.java`

Run:

`java InfrastructureGovernance`

Run tests:

`java InfrastructureGovernance --test`

The implementation requires Java 17 and no third-party libraries.

## 15. PostgreSQL Infrastructure Governance Model

The SQL implementation provides a relational governance and infrastructure-management ledger.

It separates infrastructure definitions, state, plans, approvals, policy evaluations, and execution events.

PostgreSQL is used for persistence, integrity enforcement, reporting, and transactional validation.

It is not a replacement for Terraform's execution engine.

### 15.1 Relational entities

| Entity | Responsibility |
|---|---|
| Organizations | Organizational ownership |
| Users | Infrastructure identities and roles |
| Projects | Infrastructure project definitions |
| Environments | Development and production separation |
| Configurations | Versioned Terraform configuration metadata |
| Providers | Infrastructure provider metadata |
| Resources | Declared infrastructure resources |
| Resource dependencies | Infrastructure dependency relationships |
| Infrastructure states | Recorded state metadata |
| State resources | Individual state resource records |
| Infrastructure plans | Proposed deployment operations |
| Planned changes | Individual resource changes |
| Approval requirements | Environment-level governance rules |
| Deployment approvals | Recorded deployment decisions |
| Governance policies | Infrastructure security rules |
| Policy evaluations | Policy assessment results |
| Infrastructure checks | Automated validation results |
| Deployment events | Operational audit history |
| Drift records | Differences between expected and actual state |

### 15.2 Referential integrity

Primary keys identify records.

Foreign keys enforce relationships between organizations, projects, resources, plans, and approvals.

Unique constraints prevent duplicate resource addresses and duplicate approval decisions for the same reviewer and plan.

Check constraints restrict invalid states and values.

These database controls protect the integrity of stored infrastructure metadata.

### 15.3 JSONB configuration

PostgreSQL `JSONB` stores structured configuration attributes and evaluation results.

JSONB is appropriate when infrastructure resources have different property sets.

GIN indexes support queries involving JSONB attributes.

Relational identifiers and foreign keys remain responsible for the primary relationships.

### 15.4 Infrastructure dependency records

The `resource_dependencies` table records relationships between infrastructure resources.

For example:

- Application server depends on the network.
- Application server depends on the security group.
- Database depends on the network.

The table prevents self-dependencies and duplicate dependency relationships.

The complete dependency graph must be checked for cycles before deployment.

### 15.5 Infrastructure plans

An infrastructure plan records:

- Project.
- Environment.
- Configuration revision.
- Source branch.
- State serial number.
- Plan checksum.
- Plan status.
- Creation timestamp.

`planned_changes` stores individual operations.

A single plan can contain multiple resource operations.

### 15.6 Approval workflow

Approval requirements are associated with projects and environments.

The example production environment requires two eligible approvals, including a security administrator approval.

`check_approval_eligibility()` determines whether the required approvals have been recorded.

Approval decisions are stored separately from infrastructure changes.

This distinction is important because an approval represents authorization, not execution.

### 15.7 Policy evaluation

`evaluate_plan_policies()` evaluates selected governance conditions against planned infrastructure attributes.

The included rules enforce:

- Encryption for database resources.
- Encryption for storage resources.
- Restrictions against public storage.

The implementation records policy outcomes and violations.

The sample function handles the implemented policy types. Region, cost, tagging, and additional organizational rules require their own evaluation logic.

### 15.8 Plan validation

`validate_infrastructure_plan()` checks:

- Plan existence.
- State serial consistency.
- Failed automated checks.
- Governance policy violations.

A stale plan is rejected when the recorded state serial differs from the current state serial.

This prevents an outdated plan from being treated as valid against a changed state.

The function operates on database records and does not independently guarantee that the cloud provider has remained unchanged.

### 15.9 Deployment eligibility

The `deployment_eligibility` view combines:

- Plan status.
- Approval eligibility.
- Automated checks.
- Governance evaluation.

It calculates whether the recorded plan satisfies the modeled application-level deployment conditions.

Actual Terraform execution must still verify the provider and backend conditions.

### 15.10 Transaction handling

The SQL script uses a transaction to create the demonstration environment.

A savepoint demonstrates validation without retaining the demonstration status transition.

The sample data is committed at the end of the script.

The deployment ledger does not execute cloud provisioning operations.

A production integration would require a controlled execution service to coordinate Terraform operations and database audit records.

## 16. Terraform Operational Workflow

A practical infrastructure development workflow separates configuration development, validation, security evaluation, deployment approval, execution, and monitoring.

    Infrastructure Requirement
              |
              v
       HCL Configuration
              |
              v
       Provider Initialization
              |
              v
       Formatting and Validation
              |
              v
       Security and Policy Checks
              |
              v
       Terraform Plan
              |
              v
       Plan Review and Approval
              |
              v
       Terraform Apply
              |
              v
       Remote State Update
              |
              v
       Monitoring and Drift Detection

### 16.1 Formatting

`terraform fmt` formats Terraform configuration files.

Consistent formatting improves maintainability and reduces unnecessary configuration differences.

### 16.2 Validation

`terraform validate` checks the configuration structure.

Validation does not prove that a cloud deployment will succeed.

Provider permissions, quotas, resource availability, and runtime conditions can still prevent deployment.

### 16.3 Security scanning

Security validation examines infrastructure definitions for prohibited configurations.

Relevant checks include:

- Publicly exposed storage.
- Unrestricted network access.
- Unencrypted databases.
- Excessive permissions.
- Missing resource ownership metadata.
- Unapproved regions.

### 16.4 Plan review

The deployment reviewer examines the proposed plan.

Particular attention should be given to:

- Resource replacements.
- Destructive operations.
- Network exposure.
- Database modifications.
- Storage deletion.
- IAM changes.
- Cost implications.

### 16.5 Application

After validation and approval, the deployment process executes the approved configuration.

The actual plan must be consistent with the intended configuration and current infrastructure state.

### 16.6 Monitoring

After deployment, operational monitoring verifies infrastructure availability and configuration compliance.

Drift detection identifies differences introduced outside the managed workflow.

## 17. Implementation Comparison

| Engineering dimension | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Primary purpose | Workflow simulation | Asynchronous deployment model | Governance engine | Enterprise governance | Persistent governance ledger |
| Resource modeling | Dataclasses | Objects and Maps | Structs | Records | Relational tables |
| Dependency resolution | DFS | DFS | DFS | DFS | Dependency records |
| Planning | Change objects | Event-driven plan | Deterministic plan | Typed plan | Planned-change records |
| State | JSON persistence | Map and JSON | In-memory maps | In-memory maps | JSONB and relational records |
| Policy evaluation | Validation rules | Policy engine | Policy engine | Governance interface | SQL functions |
| Drift detection | Implemented | Implemented | Implemented | Implemented | Drift records |
| Execution | Simulated | Asynchronous simulation | Simulated | Provider abstraction | Audit and validation |
| External libraries | None | Node.js built-ins | STL | Java standard library | PostgreSQL |

## 18. Engineering Limitations and Production Considerations

The five implementations are independent educational models. They do not constitute interchangeable Terraform providers or production Terraform execution engines.

Important limitations include:

- The simulated providers do not provision real cloud resources.
- The Python JSON state file is not a distributed backend.
- The JavaScript deployment lock is local to one process.
- The C++ and Java state implementations are in-memory.
- The PostgreSQL schema stores governance and execution metadata but does not execute Terraform.
- The sample policy engines implement a limited set of rules.
- The examples do not implement complete cloud-specific rollback behavior.
- State consistency and actual provider consistency require separate verification.
- Resource replacement may cause service interruption or data loss.
- Terraform state may contain sensitive information.
- Real deployments require authenticated provider operations and controlled permissions.
- Production systems require distributed locking, durable audit trails, backups, recovery procedures, and deployment concurrency controls.

A particularly important distinction is that Terraform plans, infrastructure state, and actual provider resources represent different information.

A configuration expresses the intended infrastructure.

A plan expresses proposed changes.

State records Terraform's knowledge of managed infrastructure.

The provider represents the actual infrastructure platform.

Correct infrastructure management requires these components to remain consistent through controlled planning, execution, verification, and reconciliation.
