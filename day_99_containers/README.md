# Docker Images and Containers

## 1. Containerization fundamentals

Containerization is an operating-system-level virtualization approach that packages an application and its required runtime components into an isolated execution environment.

A container provides an application with:

- An isolated process environment.
- Filesystem isolation.
- Configurable CPU and memory limits.
- Network isolation and connectivity.
- Environment variables.
- Access to persistent storage.
- A defined lifecycle.

Unlike a traditional virtual machine, a standard Linux container shares the host operating system kernel.

A virtual machine generally includes its own guest operating system and virtualized hardware. A container normally uses the host kernel while isolating processes and other operating-system resources.

### Container architecture

The principal Docker components are:

| Component | Responsibility |
|---|---|
| Docker CLI | Accepts commands from users and scripts |
| Docker Engine | Manages images, containers, networks and volumes |
| Docker daemon | Executes Docker Engine operations |
| Docker API | Provides programmatic access to the Engine |
| Docker image | Immutable application packaging artifact |
| Docker container | Runtime instance created from an image |
| Image registry | Stores and distributes images |
| Docker volume | Provides persistent storage |
| Docker network | Enables communication between containers |

The Docker client communicates with the Docker daemon through the Docker Engine API.

A simplified execution architecture is:

Developer
  |
  v
Docker CLI
  |
  v
Docker Engine API
  |
  v
Docker daemon
  |
  +------ Image management
  |
  +------ Container lifecycle
  |
  +------ Network management
  |
  +------ Volume management
  |
  v
Host operating system

## 2. Docker images

A Docker image is a read-only template used to create containers.

It contains the filesystem and metadata required to execute an application.

An image can contain:

- Base operating-system filesystem content.
- Application runtime.
- Installed dependencies.
- Application source or compiled artifacts.
- Default commands.
- Default environment configuration.
- Metadata describing execution requirements.

### Image layers

Docker images use a layered filesystem model.

Each build instruction that changes filesystem content can produce an additional image layer.

For example, a simplified Dockerfile might contain:

- `FROM python:3.13-slim`
- `WORKDIR /app`
- `COPY requirements.txt .`
- `RUN pip install -r requirements.txt`
- `COPY . .`
- `CMD ["python", "app.py"]`

The resulting image contains reusable filesystem layers.

Layer reuse is important because identical layers can be shared between images.

Benefits include:

- Reduced storage consumption.
- Faster image downloads.
- Faster builds.
- Better build-cache utilization.
- Efficient distribution of application updates.

A changed layer does not necessarily require rebuilding every preceding layer.

### Image tags and digests

An image reference commonly follows this structure:

`registry.example.com/company/api:1.0.0`

Its components are:

| Component | Meaning |
|---|---|
| Registry | Image distribution location |
| Namespace | Organization or project |
| Repository | Image name |
| Tag | Human-readable version reference |
| Digest | Content-based image identity |

Tags and digests have different purposes.

A tag is a named reference that can be reassigned to another image.

A digest identifies specific image content.

For production deployments, digest-based image references provide stronger reproducibility than relying exclusively on mutable tags.

Example:

`registry.example.com/company/api@sha256:...`

The digest identifies the image manifest content. The complete image may also reference platform-specific manifests and content layers.

### Image lifecycle

The common image workflow is:

Build
  |
  v
Tag
  |
  v
Scan
  |
  v
Push to registry
  |
  v
Pull from registry
  |
  v
Create container
  |
  v
Maintain or retire image

Important Docker commands:

| Command | Purpose |
|---|---|
| `docker build` | Build an image |
| `docker images` | List local images |
| `docker image inspect` | Inspect image metadata |
| `docker tag` | Assign another image reference |
| `docker pull` | Download an image |
| `docker push` | Upload an image |
| `docker history` | Display image layer history |
| `docker image rm` | Remove an image reference |
| `docker image prune` | Remove unused image data |

## 3. Docker containers

A container is a runtime instance created from an image.

The image defines the initial filesystem and execution configuration. The container maintains its own runtime state and writable container layer.

Multiple containers can be created from the same image.

For example:

One image: company/api:1.0

  |
  +------ Container A: development
  |
  +------ Container B: testing
  |
  +------ Container C: production

Each container has an independent runtime lifecycle.

### Container lifecycle

The implementations model these states:

| State | Meaning |
|---|---|
| Created | Container exists but has not started |
| Running | Container process is executing |
| Paused | Container processes are suspended |
| Stopped | Container has terminated normally |
| Failed | Container terminated unsuccessfully |
| Removed | Container has been deleted |

Typical lifecycle:

Created
  |
  v
Running
  |
  +------ Pause
  |         |
  |         v
  |       Paused
  |         |
  |         v
  |       Running
  |
  v
Stopped or Failed
  |
  v
Running through restart
  |
  v
Removed

Not every transition is valid.

For example:

- A created container can start.
- A running container can pause.
- A paused container can resume.
- A running container can stop.
- A removed container cannot restart.
- An already removed container cannot be inspected as an active resource.

State-transition validation prevents inconsistent runtime behavior.

### Container commands

| Command | Purpose |
|---|---|
| `docker create` | Create a container without starting it |
| `docker run` | Create and start a container |
| `docker ps` | List running containers |
| `docker ps -a` | List all containers |
| `docker start` | Start an existing container |
| `docker stop` | Gracefully stop a container |
| `docker restart` | Restart a container |
| `docker pause` | Suspend container processes |
| `docker unpause` | Resume suspended processes |
| `docker exec` | Execute a process inside a running container |
| `docker logs` | Retrieve container output |
| `docker inspect` | Retrieve detailed container configuration |
| `docker stats` | Display resource usage |
| `docker rm` | Remove a container |

## 4. Container isolation and operating-system mechanisms

Containers rely on operating-system capabilities rather than requiring a separate guest kernel for every application.

### Namespaces

Linux namespaces isolate selected operating-system resources.

| Namespace | Isolation purpose |
|---|---|
| PID | Process identifiers |
| NET | Network interfaces and network configuration |
| MNT | Filesystem mount points |
| UTS | Hostname and domain information |
| IPC | Inter-process communication |
| USER | User and group identifiers |
| Cgroup | Cgroup namespace visibility |

Namespaces provide separation between container processes and the host environment.

### Control groups

Control groups, commonly called cgroups, manage and account for resource consumption.

They support controls for:

- CPU allocation.
- Memory consumption.
- Process counts.
- Block I/O.
- Resource accounting.

CPU and memory limits are important because an uncontrolled container can consume resources required by other workloads.

The implementations distinguish requested resource allocations from available host capacity.

A production scheduler must also account for actual cgroup configuration, reservations, overhead, and resource contention.

### Linux capabilities

Linux capabilities divide traditional root privileges into smaller permission groups.

A container should receive only the capabilities required by its application.

Running a container as root does not automatically mean it has unrestricted host root privileges, but it increases the consequences of configuration errors and isolation weaknesses.

### Security boundaries

Important container security controls include:

- Avoid unnecessary privileged mode.
- Run applications as non-root users.
- Drop unnecessary Linux capabilities.
- Apply seccomp restrictions.
- Use AppArmor or SELinux where supported.
- Limit memory and CPU consumption.
- Protect Docker daemon access.
- Avoid exposing the Docker socket to untrusted containers.
- Use trusted image registries.
- Scan image dependencies.
- Pin production images by digest.
- Store secrets outside ordinary environment configuration.

Docker daemon access is particularly sensitive because access to a privileged daemon can provide substantial control over the host.

## 5. Container networking

Docker networking allows containers to communicate with one another and external systems.

### Network drivers

| Driver | Purpose |
|---|---|
| Bridge | Connects containers through a local virtual bridge |
| Host | Uses the host network namespace |
| None | Disables normal container networking |
| Overlay | Connects workloads across supported Docker hosts |

Bridge networks are commonly used for communication between applications on a single Docker host.

Overlay networking is useful in supported multi-host deployment environments.

### Port publishing

Containers can expose application ports through host-port mappings.

Example:

`docker run -p 8080:8000 company/api:1.0`

The mapping means:

- Host port: 8080
- Container port: 8000

External clients connect to the published host port.

Port conflicts occur when two containers attempt to use the same host address, port and protocol combination.

The implementations validate port assignments before container creation.

### Network isolation

An internal application network can contain:

- API containers.
- Database containers.
- Background workers.
- Internal services.

A frontend network can be separated from a backend network.

This reduces unnecessary connectivity and helps enforce application security boundaries.

## 6. Persistent storage

A container's writable filesystem layer is associated with its lifecycle.

Removing a container does not mean application data should automatically be lost.

Docker volumes provide persistent storage independently of the container's writable layer.

### Storage distinctions

| Storage mechanism | Purpose |
|---|---|
| Image layers | Read-only application filesystem content |
| Container writable layer | Runtime filesystem changes |
| Named volume | Persistent Docker-managed storage |
| Bind mount | Maps a host filesystem path |
| tmpfs mount | Provides temporary memory-backed storage |

### Volume lifecycle

Create volume
  |
  v
Attach to container
  |
  v
Write application data
  |
  v
Stop container
  |
  v
Remove container
  |
  v
Persistent data remains in volume

The Python, JavaScript, C++ and Java implementations maintain volume data independently from container objects.

The PostgreSQL implementation represents volumes and container-volume attachments through separate relational tables.

Production storage requires additional controls such as backup, encryption, access permissions, capacity management and recovery testing.

## 7. Container resource management

A container runtime must manage available host resources.

### CPU allocation

CPU limits control the amount of processing capacity available to a container.

A host with eight CPU cores cannot provide unlimited CPU allocations to its workloads.

### Memory allocation

Memory limits prevent a container from consuming unlimited host memory.

Memory exhaustion can result in process termination or an out-of-memory event.

The implementations validate:

- Positive CPU allocations.
- Minimum memory requirements.
- Maximum configured resource values.
- Available host capacity.
- Resource release after stopping or removing active containers.

### Resource accounting

The runtime tracks:

`Available CPU = Host CPU - Allocated CPU`

`Available Memory = Host Memory - Allocated Memory`

The resource accounting logic treats running and paused containers as allocated workloads.

A production implementation must also consider CPU shares, quotas, throttling, reservations, cgroup versions and host-level overhead.

## 8. Health checks and restart policies

A container's process state and application health are different concepts.

A running container may contain an application that is unable to respond correctly.

Health monitoring evaluates whether the application is functioning as expected.

Common health states:

- Starting
- Healthy
- Unhealthy

Docker supports image-level and container-level health-check configuration through Dockerfile instructions and runtime options.

Example health-check instruction:

`HEALTHCHECK --interval=30s --timeout=5s --retries=3 CMD curl -f http://localhost:8000/health || exit 1`

### Restart policies

| Policy | Behavior |
|---|---|
| no | Do not automatically restart |
| always | Restart after termination |
| on-failure | Restart after unsuccessful termination |
| unless-stopped | Restart unless explicitly stopped |

Restart policies help recover from process failures.

They do not replace application-level resilience, monitoring, load balancing, or orchestration.

The sample implementations simulate failure and restart behavior. Their restart models do not implement Docker's complete daemon-specific restart timing, backoff and manual-stop semantics.

## 9. Container image security

Images introduce supply-chain risks because they contain application code, dependencies and runtime components.

A deployment policy can evaluate an image before allowing it to execute.

Important checks include:

| Control | Purpose |
|---|---|
| Trusted registry | Restricts approved image sources |
| Digest pinning | Identifies specific image content |
| Vulnerability scanning | Detects known security weaknesses |
| Severity policy | Establishes acceptable vulnerability thresholds |
| Non-root execution | Reduces privilege exposure |
| Read-only root filesystem | Restricts filesystem modifications |
| Privileged-mode restriction | Prevents unnecessary elevated runtime privileges |
| Architecture validation | Ensures host and image compatibility |

A vulnerability count alone is not a complete security assessment. Production policies should consider vulnerability identifiers, exploitability, fix availability, exception expiry, image provenance and scan freshness.

## 10. Python implementation

File purpose: container lifecycle and image management simulation.

The Python script uses dataclasses, enums, dictionaries, immutable image layers, custom exceptions and resource accounting.

### Main components

| Component | Responsibility |
|---|---|
| `ImageLayer` | Represents a content-addressed image layer |
| `Image` | Stores image metadata and digest |
| `ResourceLimits` | Validates resource allocations |
| `Container` | Stores runtime state |
| `Volume` | Stores persistent application data |
| `ContainerManager` | Controls container operations |
| `HostResources` | Defines host capacity |

### Important mechanisms

**Image construction**

The `build_image()` method creates image layers and calculates a digest using SHA-256.

**Image tagging**

The `tag_image()` method creates another reference to the same layer content.

**Container creation**

The `create_container()` method validates:

- Image availability.
- Architecture compatibility.
- Vulnerability policy.
- Port availability.
- Environment configuration.
- Volume existence.
- Resource configuration.

**Lifecycle management**

The manager provides start, stop, pause, resume, restart and removal operations.

**Resource accounting**

CPU and memory are allocated during startup and released when active containers stop or are removed.

**Persistent storage**

Volume data remains available after the associated container is removed.

**Audit events**

Lifecycle operations are recorded with timestamps and resource identifiers.

### Complexity

- Image lookup: average O(1).
- Container lookup: average O(1).
- Name lookup: average O(1).
- Port conflict detection: O(C × P), where C is the number of containers and P is the number of port mappings examined.
- Resource reporting: O(C).

The implementation is a simulator, not a replacement for the Docker Engine API.

## 11. JavaScript implementation

File purpose: event-driven runtime management and deployment admission.

The JavaScript implementation uses Node.js standard-library capabilities.

### Main components

| Component | Responsibility |
|---|---|
| `ImageRegistry` | Manages immutable image references |
| `DeploymentPolicy` | Evaluates deployment restrictions |
| `ContainerRuntime` | Controls container lifecycle |
| `EventEmitter` | Publishes runtime events |
| `Map` | Maintains image, container, network and volume registries |
| `Set` | Maintains unique identifiers and network membership |

### Event-driven architecture

The runtime emits events such as:

- `image:registered`
- `container:created`
- `container:started`
- `container:stopped`
- `container:health`
- `network:connected`
- `container:removed`

Other application components can subscribe to these events.

For example, a monitoring service could consume a container health event and update an operational dashboard.

### Asynchronous inspection

The registry exposes an asynchronous `inspect()` method.

This represents an asynchronous runtime integration pattern without introducing external npm dependencies.

### Policy evaluation

The deployment policy checks:

- Vulnerability limits.
- Supported architectures.
- Digest pinning.
- Memory requirements.
- Permitted host ports.

The implementation separates policy evaluation from runtime execution.

A rejected deployment does not create a container.

## 12. C++17 implementation

File purpose: container governance and resource-control engine.

The C++ program uses explicit domain models, STL containers, validation functions and exception-based error handling.

### Main components

| Component | Responsibility |
|---|---|
| `Image` | Image identity and metadata |
| `ImageLayer` | Image layer representation |
| `Container` | Runtime configuration and lifecycle |
| `HostCapacity` | Host resource limits |
| `GovernancePolicy` | Security and deployment requirements |
| `ContainerEngine` | Runtime and governance management |
| `EligibilityResult` | Deployment evaluation outcome |

### Governance evaluation

The engine evaluates:

- Image vulnerability count.
- Vulnerability severity.
- Digest pinning.
- Privileged execution.
- Root execution.
- Read-only filesystem configuration.
- Host-port restrictions.
- Reviewer approvals.
- Automated status checks.

### Separation of responsibilities

`evaluateDeployment()` evaluates security and configuration requirements.

`evaluateGovernance()` evaluates reviewer decisions and status checks.

This separation prevents the security admission policy from becoming mixed with runtime lifecycle management.

### Resource management

The engine checks host capacity before starting a container.

An invalid resource request is rejected before resource accounting changes.

The implementation also verifies that removing an active container releases its allocated resources.

## 13. Java 17 implementation

File purpose: enterprise container governance and lifecycle management.

The Java program uses records, enums, immutable collections, service classes and custom exceptions.

### Domain model

The application separates:

- Image identity.
- Image layers.
- Container configuration.
- Resource limits.
- Security configuration.
- Reviewer approvals.
- Automated checks.
- Deployment eligibility.
- Runtime audit events.

### DeploymentPolicy

The policy evaluates technical security requirements.

It rejects deployments that violate:

- Vulnerability thresholds.
- Image severity restrictions.
- Architecture requirements.
- Minimum memory configuration.
- Digest-pinning requirements.
- Non-root execution.
- Read-only filesystem requirements.
- Privileged-mode restrictions.
- Allowed host-port restrictions.

### ApprovalPolicy

The approval policy determines whether the required number of eligible reviewers has approved a deployment.

Duplicate reviewer identities and inactive reviewer eligibility are important governance considerations.

The example evaluates eligible reviewers and approval counts. Production systems should also implement approval revocation, reviewer separation of duties and approval expiry enforcement.

### ContainerService

The service manages:

- Container creation.
- Lifecycle transitions.
- Resource allocation.
- Health status.
- Network membership.
- Persistent volumes.
- Approval recording.
- Status-check recording.
- Audit history.

The implementation uses immutable records for configuration and report objects while maintaining mutable lifecycle state inside controlled service objects.

## 14. PostgreSQL implementation

File purpose: relational persistence for container infrastructure and deployment governance.

The database uses the `container_platform` schema.

### Relational model

The principal relationships are:

Registry
  |
  v
Image Repository
  |
  v
Images
  |
  +------ Image Tags
  |
  +------ Image Layers
  |
  +------ Security Scans
  |
  v
Containers
  |
  +------ Host
  |
  +------ Deployment Policy
  |
  +------ Port Mappings
  |
  +------ Environment Variables
  |
  +------ Volume Attachments
  |
  +------ Network Memberships
  |
  +------ Reviews
  |
  +------ Status Checks
  |
  +------ Audit Events
  |
  v
Deployment Eligibility

### Database integrity

The schema uses:

- Primary keys for entity identification.
- Foreign keys for relational integrity.
- Unique constraints for image tags and container names.
- Check constraints for resource limits and port ranges.
- Enum types for lifecycle states and decisions.
- Indexes for frequently accessed operational data.
- JSONB for structured audit information.

### Image identity and tagging

The `images` table represents immutable image identities.

The `image_tags` table represents named image references.

This separation is important because multiple tags can reference the same image identity, while a tag can be reassigned according to registry policy.

### Lifecycle enforcement

The `enforce_container_transition()` trigger rejects invalid container state transitions.

The `audit_container_changes()` trigger automatically records lifecycle state changes.

This provides database-level enforcement rather than depending entirely on application code.

### Deployment evaluation

The database implements three principal functions:

- `evaluate_container_deployment()`
- `evaluate_deployment_governance()`
- `evaluate_full_deployment()`

The first evaluates security and resource requirements.

The second evaluates reviewer approvals and automated checks.

The third combines both results.

The `process_deployment()` procedure stores the eligibility result and records the decision.

### Reporting

The database includes:

- `image_inventory`
- `host_resource_utilization`

It also includes queries for image layers, container states, network memberships, persistent storage, image vulnerability distribution, deployment eligibility and audit history.

### Transactions

The lifecycle processing example uses transactional execution.

An invalid state transition raises an exception and rolls back the failed statement.

The deployment example checks eligibility before changing a container to the running state.

## 15. Important technical distinctions

| Concept | Meaning |
|---|---|
| Image | Immutable application packaging artifact |
| Image layer | Filesystem content layer |
| Image tag | Named image reference |
| Image digest | Content-based image identifier |
| Container | Runtime instance of an image |
| Container writable layer | Runtime filesystem changes |
| Volume | Persistent storage |
| Bind mount | Host directory or file mounted into a container |
| Network | Communication environment |
| Namespace | Isolation of operating-system resources |
| Cgroup | Resource accounting and control |
| Health check | Application health evaluation |
| Restart policy | Runtime restart behavior |
| Registry | Image distribution service |
| Dockerfile | Instructions used to construct an image |
| Docker daemon | Background service managing Docker resources |

An image is not a running application.

A container is not a virtual machine.

A container's writable layer is not equivalent to persistent storage.

A running state does not guarantee application health.

A successful image build does not establish that the image is secure.

A successful deployment policy evaluation does not guarantee application availability.

These distinctions are essential when designing reliable containerized systems.

## 16. Practical deployment workflow

A production container deployment generally follows this sequence:

1. Develop the application.
2. Define the image build instructions.
3. Build the image.
4. Inspect the generated image.
5. Scan image dependencies and vulnerabilities.
6. Assign a version tag.
7. Identify the image using its digest.
8. Push the image to a trusted registry.
9. Evaluate deployment configuration.
10. Allocate CPU and memory limits.
11. Configure networks and port mappings.
12. Attach persistent storage where required.
13. Supply configuration and secrets securely.
14. Create and start the container.
15. Monitor health, logs and resource consumption.
16. Apply restart and recovery policies.
17. Update or remove obsolete containers and images.

## 17. Implementation limitations

The five implementations are educational management models rather than production Docker Engine replacements.

| Area | Implementation boundary |
|---|---|
| Image building | Models image layers and metadata; does not build OCI images |
| Registry | Uses local in-memory or relational image records |
| Container execution | Simulates runtime state; does not create operating-system processes |
| Networking | Models memberships and port allocation; does not configure real network interfaces |
| Volumes | Models persistent data; does not mount host filesystems |
| Security scanning | Uses supplied vulnerability metadata; does not execute a vulnerability scanner |
| Resource limits | Simulates allocation; does not configure Linux cgroups |
| Health checks | Models health state; does not execute application health commands |
| Restart behavior | Simulates restart decisions; does not reproduce the complete Docker restart manager |
| Governance | Evaluates modeled deployment policies; does not implement a complete enterprise authorization system |
| PostgreSQL | Stores relational operational records; it does not control a Docker daemon |

The implementations provide separate perspectives on image identity, container lifecycle, runtime configuration, security policy, resource allocation, persistence and deployment governance.

Their shared domain concepts make it possible to compare procedural simulation, event-driven runtime design, systems-level resource management, enterprise domain modeling and relational database enforcement.
