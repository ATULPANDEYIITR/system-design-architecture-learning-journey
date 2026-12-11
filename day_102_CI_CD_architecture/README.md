# CI/CD Architecture: Build, Test and Deployment Pipelines

## 1. System Architecture

This project models an enterprise Continuous Integration and Continuous Delivery/Deployment architecture.

It covers the movement of source-code changes through automated validation, artifact production, release authorization and deployment.

The implementations use five complementary engineering perspectives:

| Component | Responsibility |
|---|---|
| Python | Pipeline simulation and workflow execution |
| JavaScript | Asynchronous event-driven orchestration |
| C++17 | Repository governance and merge-eligibility engine |
| Java 17 | Enterprise release and governance services |
| PostgreSQL | Persistent pipeline, repository and deployment data |

The central architecture separates source-code management, pipeline execution, release governance and deployment.

### Architecture diagram

Repository
    |
    v
Source Branch and Commits
    |
    v
Pull Request
    |
    v
Continuous Integration
    |
    +---- Build
    |
    +---- Unit Tests
    |
    +---- Integration Tests
    |
    +---- Security Scanning
    |
    v
Artifact Packaging
    |
    v
Artifact Integrity and Provenance
    |
    v
Release Eligibility
    |
    +---- Staging Deployment
    |
    +---- Production Approval
    |
    v
Production Deployment
    |
    v
Monitoring and Audit History

## 2. CI/CD Terminology

### Continuous Integration

Continuous Integration (CI) is the practice of integrating source-code changes frequently and automatically validating those changes.

A CI pipeline normally performs:

- Source retrieval.
- Dependency resolution.
- Compilation or application building.
- Unit testing.
- Integration testing.
- Static analysis.
- Security scanning.
- Build artifact generation.

The purpose is to identify defects before software reaches a deployment environment.

### Continuous Delivery

Continuous Delivery automates software preparation and validation so that a release is ready for deployment.

Production deployment may require a separate human authorization.

A successfully completed delivery pipeline does not necessarily mean that the software has already been deployed to production.

### Continuous Deployment

Continuous Deployment extends automation to production deployment.

When all required validation and governance conditions pass, the system can release software without a separate manual production release decision.

Continuous Delivery and Continuous Deployment are therefore different operating models.

| Property | Continuous Delivery | Continuous Deployment |
|---|---|---|
| Build automation | Yes | Yes |
| Automated testing | Yes | Yes |
| Artifact generation | Yes | Yes |
| Production authorization | May be manual | Normally automated |
| Production deployment | Authorized release | Automatic eligible release |

## 3. Pipeline Architecture

A pipeline is an ordered or dependency-driven collection of execution jobs.

Each job performs a defined operation and produces an execution result.

### 3.1 Build stage

The build stage converts source code into an executable or distributable representation.

Typical operations include:

- Source checkout.
- Dependency resolution.
- Compilation.
- Application bundling.
- Build configuration validation.

A failed build prevents dependent jobs from executing.

Build reproducibility requires controlled dependencies, consistent build environments and traceable source revisions.

### 3.2 Unit testing

Unit tests validate individual functions, classes or modules.

They normally execute without requiring the complete production infrastructure.

The test results distinguish:

- Passed tests.
- Failed tests.
- Skipped tests.
- Execution duration.

A pipeline should fail when required unit tests fail.

### 3.3 Integration testing

Integration tests evaluate interactions between components.

Examples include:

- API and database integration.
- Authentication and authorization integration.
- Cache and application integration.
- Service-to-service communication.
- Message queue processing.

A unit-tested application may still fail integration testing because individually correct components can interact incorrectly.

### 3.4 Security scanning

Security scanning identifies potential vulnerabilities and policy violations.

The implementations distinguish security findings by severity:

| Severity | Meaning |
|---|---|
| INFO | Informational observation |
| LOW | Limited security impact |
| MEDIUM | Requires investigation |
| HIGH | Significant security risk |
| CRITICAL | Severe security risk |

Production release policies should define which findings block deployment.

A finding marked as fixed, accepted or a false positive should retain its remediation history.

Security scanning is not a substitute for secure development, penetration testing or runtime security monitoring.

### 3.5 Packaging

Packaging produces an identifiable release artifact.

Examples include:

- Executable binaries.
- Container images.
- Application packages.
- Deployment bundles.
- Library distributions.

Each artifact should have:

- A unique name.
- A version.
- A source commit identifier.
- A cryptographic checksum.
- A storage location.
- A verification state.

The artifact must correspond to the source revision that passed validation.

### 3.6 Deployment

Deployment transfers a verified artifact into a target environment.

The implementations model three environments:

| Environment | Purpose |
|---|---|
| Development | Initial development validation |
| Staging | Pre-production validation |
| Production | Live operational deployment |

Production policies can require a restricted source branch, completed pipeline stages and independent approvals.

## 4. Pipeline Dependencies and Execution

### Directed acyclic graph

A pipeline can be represented as a directed acyclic graph (DAG).

A DAG defines dependencies between jobs rather than relying exclusively on a fixed sequence.

The example pipeline uses this structure:

Build
  |
  +---- Unit Tests --------+
  |                        |
  +---- Integration Tests -+---- Package
  |                        |
  +---- Security Scan -----+

The build must finish before testing and security scanning can start.

The packaging stage waits for all required upstream jobs.

### Topological scheduling

Topological sorting determines a valid execution order for a dependency graph.

Kahn's algorithm is used in the Python, JavaScript, C++ and Java implementations.

Its time complexity is:

- Time: O(V + E)
- Space: O(V + E)

Where:

- V represents pipeline jobs.
- E represents dependency relationships.

A dependency cycle makes execution impossible and must be rejected before the pipeline starts.

### Parallel execution

Independent jobs can execute concurrently.

For example, unit testing, integration testing and security scanning may run simultaneously after a successful build.

The JavaScript implementation uses asynchronous promises and a concurrency limit.

The Python, C++ and Java examples demonstrate dependency scheduling and controlled state transitions rather than claiming that their sample execution engines are production-grade parallel schedulers.

### Failure propagation

The system distinguishes:

- `PENDING`: Job has not started.
- `RUNNING`: Job is executing.
- `SUCCESS`: Job completed successfully.
- `FAILED`: Job failed after its permitted attempts.
- `SKIPPED`: Job did not execute because of a failed dependency or pipeline policy.
- `CANCELLED`: Execution was stopped.

A failed required job blocks downstream dependent jobs.

Retry policies are useful for temporary infrastructure failures, but they must not conceal persistent compilation errors or deterministic test failures.

## 5. Pipeline Artifacts and Integrity

An artifact is the output of a successful build or packaging operation.

An artifact is distinct from its source branch and source commits.

A branch is a moving reference to repository history. An artifact is a separately identifiable output produced from a particular source revision and build configuration.

### Checksum verification

The Python and JavaScript implementations calculate SHA-256 checksums.

A checksum can detect unexpected changes to artifact content.

The PostgreSQL implementation stores the checksum and provenance metadata.

Checksum verification does not independently establish who produced an artifact or whether the build environment was trustworthy.

A production system should also maintain signed provenance, trusted build identities, access-controlled artifact storage and immutable release records.

### Artifact provenance

Provenance establishes the relationship between:

- Repository.
- Source commit.
- Pipeline execution.
- Build configuration.
- Artifact.
- Deployment.

This relationship supports investigation, release traceability and rollback decisions.

## 6. Release Governance

Pipeline success and deployment eligibility are separate decisions.

A technically successful build does not automatically establish that a release is authorized.

Release governance evaluates operational and organizational conditions.

Examples include:

- Required pipeline stages.
- Approved source branches.
- Artifact verification.
- Production authorization.
- Security acceptance.
- Release identity.
- Environment restrictions.

### Approval gates

An approval gate requires an authorized person or policy decision before deployment.

The Python and Java implementations model production approvals as distinct from successful automated jobs.

The JavaScript implementation evaluates approval identities through a release policy.

The PostgreSQL schema records individual approvals with their environment and artifact references.

An approval should identify the artifact being released, not merely a general statement that a project is ready.

## 7. Implementation Details

### Python implementation

The Python file uses:

- `dataclasses` for domain objects.
- `Enum` for execution states.
- Dictionaries for job and artifact storage.
- Sets for completed pipeline stages.
- `deque` for graph traversal.
- SHA-256 for artifact verification.
- Exceptions for invalid states and failed policies.
- JSON serialization for execution reporting.

The `Pipeline` class validates the dependency graph and executes jobs in topological order.

The `DeploymentService` evaluates environment-specific policies before recording a deployment.

The failure demonstration verifies that failed builds block dependent test jobs.

The execution model uses fail-fast behavior and sequential job execution. It is intended to illustrate workflow state and dependency correctness, not to replace a distributed build runner.

### JavaScript implementation

The JavaScript file uses Node.js capabilities:

- `EventEmitter` for pipeline lifecycle events.
- `Map` for job and artifact registries.
- `Set` for completed stages.
- Promises for asynchronous job execution.
- `Promise.race` for timeout enforcement.
- `AbortController` for cancellation signaling.
- `crypto` for UUIDs and SHA-256.
- `fs/promises` for asynchronous report storage.

The scheduler starts independent jobs subject to a concurrency limit.

Pipeline events include:

| Event | Meaning |
|---|---|
| `pipeline:started` | Execution started |
| `job:started` | A job began |
| `job:attempt-failed` | An execution attempt failed |
| `job:succeeded` | A job completed |
| `job:failed` | All permitted attempts failed |
| `job:skipped` | A job was blocked |
| `pipeline:finished` | Final pipeline state recorded |

The report is written as `cicd-report.json` in the current working directory.

The timeout mechanism signals cancellation through an abort controller. A job must cooperate with its abort signal to stop an external operation reliably.

### C++17 implementation

The C++ program implements a repository governance engine.

Its domain model includes:

- `Repository`
- `Branch`
- `Commit`
- `PullRequest`
- `Review`
- `StatusCheck`
- `ProtectionPolicy`
- `Artifact`
- `EligibilityResult`

The `CIEngine` validates pipeline dependencies and rejects cycles.

The `Repository` class evaluates repository-level merge conditions.

The `ReleaseEngine` validates the final artifact and deployment decision.

The implementation uses STL containers for indexed access and efficient membership checks.

The governance engine separates review decisions from repository enforcement and deployment authorization.

### Java 17 implementation

The Java program uses explicit enterprise domain types and service boundaries.

Its primary components are:

| Component | Responsibility |
|---|---|
| `PipelineEngine` | Job scheduling and execution |
| `PipelineJob` | Individual pipeline job state |
| `GovernanceService` | Merge eligibility evaluation |
| `DeploymentPolicy` | Environment-specific release conditions |
| `DeploymentService` | Deployment registration |
| `ApprovalRule` | Approval requirements |
| `ProtectionPolicy` | Protected-branch enforcement |
| `AuditEvent` | Operational event history |

Java records represent immutable values such as commits, reviews, status checks, artifacts and deployments.

Interfaces separate job execution behavior from pipeline scheduling.

The `GovernanceService` independently evaluates approvals, status checks, discussion resolution and branch protection requirements.

The `DeploymentService` verifies that the artifact provenance commit matches the release commit.

### PostgreSQL implementation

The database uses the `cicd` schema.

Its relational model connects repository operations to deployment operations.

| Table group | Main tables |
|---|---|
| Repository | `repositories`, `repository_users`, `repository_memberships` |
| Source control | `branches`, `commits`, `commit_changes` |
| Pull Requests | `pull_requests`, `pull_request_commits` |
| Reviews | `reviews`, `review_comments` |
| Pipeline definition | `pipeline_definitions`, `pipeline_jobs`, `job_dependencies` |
| Pipeline execution | `pipeline_runs`, `job_executions` |
| Quality | `status_check_results`, `test_results`, `security_findings` |
| Artifacts | `artifacts` |
| Governance | `branch_protection_policies`, `required_branch_checks`, `code_owners` |
| Release | `deployment_approvals`, `deployments` |
| Audit | `audit_events` |

Foreign keys preserve relationships between source records, execution records and release records.

Check constraints validate state values and numerical limits.

Partial indexes support queries involving unresolved discussions and open security findings.

The triggers validate Pull Request branch ownership, commit repository consistency and job dependency ownership.

The stale-review trigger marks earlier approvals stale when the Pull Request's associated commit changes.

The merge procedure uses row locking and a transaction to prevent concurrent merge operations from independently changing the same Pull Request.

## 8. Database Workflow

The database workflow follows this sequence:

Repository
    |
    v
Branch Creation
    |
    v
Commit Registration
    |
    v
Pull Request Registration
    |
    v
Pipeline Run
    |
    +---- Job Executions
    |
    +---- Test Results
    |
    +---- Security Findings
    |
    v
Status Check Results
    |
    v
Artifact Registration
    |
    v
Release Approval
    |
    v
Deployment Eligibility
    |
    v
Deployment Record
    |
    v
Audit Events

The `evaluate_merge_eligibility` function returns an eligibility decision and its blocking reason.

The `pipeline_is_successful` function verifies that a pipeline execution and all required jobs have succeeded.

The `evaluate_deployment_eligibility` function checks artifact verification, pipeline state, production branch restrictions and release approvals.

The `merge_pull_request` procedure performs the merge after evaluating repository governance.

The `deploy_artifact` procedure records an eligible deployment and its audit event.

The reporting views provide pipeline, deployment and security summaries.

## 9. Quality Gates and Release Rules

A quality gate is a condition that must be satisfied before execution proceeds to a later stage.

The following example represents a production release policy:

| Gate | Requirement |
|---|---|
| Build | Successful |
| Unit tests | Required tests pass |
| Integration tests | Required integrations pass |
| Security | No blocking findings |
| Packaging | Artifact generated |
| Integrity | Checksum verified |
| Provenance | Source commit verified |
| Approval | Required release approvals obtained |
| Environment | Source branch authorized |

A failed gate prevents the next controlled operation.

Quality gates should be deterministic, measurable and traceable.

## 10. Failure Scenarios

| Failure | Expected behavior |
|---|---|
| Compilation error | Build fails |
| Unit-test failure | Pipeline fails |
| Integration failure | Dependent packaging blocked |
| Critical vulnerability | Security gate blocks release |
| Dependency cycle | Pipeline definition rejected |
| Unknown dependency | Pipeline definition rejected |
| Timeout | Job attempt fails |
| Exhausted retries | Job marked failed |
| Missing artifact | Deployment rejected |
| Invalid checksum | Artifact rejected |
| Unapproved release | Production deployment blocked |
| Unauthorized branch | Deployment rejected |
| Incomplete pipeline | Release rejected |
| Missing provenance | Release rejected |

A production implementation should also address infrastructure failures, distributed worker crashes, duplicate event delivery, secret exposure, deployment rollback and partially completed external operations.

## 11. Security Architecture

CI/CD systems have access to source repositories, build infrastructure, credentials and deployment environments.

They therefore require security controls at every pipeline stage.

Important controls include:

- Least-privilege repository and deployment permissions.
- Short-lived credentials where supported.
- Secret storage outside source code and build logs.
- Restricted access to production deployment environments.
- Dependency integrity verification.
- Build artifact provenance.
- Signed artifacts and release attestations.
- Security scanning of dependencies and source code.
- Isolated build workers.
- Immutable audit records.
- Protected pipeline configuration.
- Restricted administrator bypass.
- Separation of development and production permissions.

Build scripts should not receive unrestricted production credentials.

Production credentials should be made available only to the deployment operation that requires them.

Pipeline logs must not expose access tokens, passwords, private keys or sensitive environment variables.

## 12. Performance and Scalability

Pipeline execution performance depends on job duration, dependency structure, available workers and resource allocation.

Important optimization decisions include:

**Parallel execution:** Independent jobs can execute concurrently.

**Dependency caching:** Reusing verified dependencies reduces repeated downloads and installation work.

**Incremental builds:** Rebuilding only affected components can reduce execution time.

**Artifact reuse:** A verified artifact should be promoted between environments rather than rebuilt independently for each environment.

**Test partitioning:** Large test suites can be divided into independent execution groups.

**Resource limits:** Concurrency and worker allocation should reflect available CPU, memory and network capacity.

**Database indexing:** Frequently filtered execution, repository, status and timestamp columns should be indexed.

**Retention:** Old build logs, temporary artifacts and execution records should follow explicit retention policies.

A simplified sequential execution time is:

`T = T_build + T_test + T_security + T_package`

With independent jobs running concurrently, total time can approach the duration of the longest dependency path, subject to worker availability and resource contention.

## 13. Reliability and Operational Considerations

Retries should be limited to operations that can safely be repeated.

A deployment operation should use an idempotency key or equivalent release identity to avoid duplicate deployments after network failures.

Pipeline systems should preserve enough information to reconstruct:

- Which commit was built.
- Which pipeline definition was used.
- Which jobs succeeded.
- Which tests failed.
- Which security findings were detected.
- Which artifact was produced.
- Who authorized the release.
- Which environment received the artifact.

Deployment failure should not automatically be treated as a successful rollback.

A rollback must be an explicit operation with its own authorization, artifact reference and audit record.

The sample implementations demonstrate state transitions and release policy checks. They do not implement distributed worker recovery, real container execution, production secret management, external deployment APIs or complete rollback orchestration.

## 14. Execution Requirements

| File | Runtime | External dependencies |
|---|---|---|
| Python | Python 3.10+ | None |
| JavaScript | Node.js 20+ | None |
| C++17 | C++17 compiler | None |
| Java | Java 17 | None |
| PostgreSQL | PostgreSQL 15+ | `pgcrypto` extension |

The Python and JavaScript programs create execution reports in the working directory.

The C++ program demonstrates dependency validation, merge eligibility and branch restrictions.

The Java program demonstrates pipeline services, governance and environment-specific deployment.

The SQL script creates its schema, tables, constraints, indexes, triggers, functions, procedures, sample data and reporting queries.

The database script should be executed in an isolated learning database because it creates database objects and sample operational records.

## 15. Key Architectural Distinctions

The following concepts must remain separate:

| Concept | What it represents |
|---|---|
| Source branch | A repository reference containing source history |
| Commit | An immutable source revision |
| Pipeline | An automated execution workflow |
| Pipeline job | An individual executable operation |
| Status check | A recorded validation result |
| Artifact | A versioned output of a build |
| Artifact provenance | Evidence linking an artifact to its source and build |
| Release approval | Authorization to release an artifact |
| Deployment | Installation or activation in an environment |
| Rollback | A controlled reversal to a previous release |

A successful pipeline does not automatically authorize production deployment.

A verified artifact does not independently establish deployment eligibility.

A release approval does not prove that tests passed.

Production release requires the combination of technical validation, artifact integrity, authorization and environment-specific policy enforcement.
