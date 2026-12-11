#!/usr/bin/env python3
"""
CI/CD Architecture: Build, Test, and Deployment Pipeline Simulator

Features:
- Directed acyclic pipeline dependency graph
- Build, test, security, packaging, and deployment stages
- Job validation and dependency management
- Parallel-ready execution model
- Retry handling and failure propagation
- Artifact tracking and integrity verification
- Environment-specific deployment policies
- Manual production approval
- Pipeline execution history and JSON reporting
- Unit-style assertions and failure scenarios

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import hashlib
import json
import logging
import time
import uuid

from collections import defaultdict, deque
from dataclasses import dataclass, field, asdict
from enum import Enum
from pathlib import Path
from typing import Callable, Any


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(message)s",
)
logger = logging.getLogger("cicd")


class PipelineError(Exception):
    pass


class ValidationError(PipelineError):
    pass


class DependencyError(PipelineError):
    pass


class ExecutionError(PipelineError):
    pass


class ApprovalError(PipelineError):
    pass


class JobStatus(str, Enum):
    PENDING = "pending"
    RUNNING = "running"
    SUCCESS = "success"
    FAILED = "failed"
    SKIPPED = "skipped"


class PipelineStatus(str, Enum):
    CREATED = "created"
    RUNNING = "running"
    SUCCESS = "success"
    FAILED = "failed"


class Environment(str, Enum):
    DEVELOPMENT = "development"
    STAGING = "staging"
    PRODUCTION = "production"


class Stage(str, Enum):
    BUILD = "build"
    TEST = "test"
    SECURITY = "security"
    PACKAGE = "package"
    DEPLOY = "deploy"


@dataclass(frozen=True)
class Artifact:
    name: str
    version: str
    content: str
    checksum: str

    @classmethod
    def create(cls, name: str, version: str, content: str) -> Artifact:
        if not name.strip() or not version.strip():
            raise ValidationError("Artifact name and version are required.")

        digest = hashlib.sha256(content.encode("utf-8")).hexdigest()
        return cls(name, version, content, digest)

    def verify(self) -> bool:
        calculated = hashlib.sha256(
            self.content.encode("utf-8")
        ).hexdigest()
        return calculated == self.checksum


@dataclass
class Job:
    name: str
    stage: Stage
    action: Callable[["PipelineContext"], Any]
    dependencies: list[str] = field(default_factory=list)
    max_retries: int = 0
    timeout_seconds: float = 30.0
    status: JobStatus = JobStatus.PENDING
    attempts: int = 0
    error: str | None = None
    result: Any = None
    duration: float = 0.0

    def __post_init__(self):
        if not self.name.strip():
            raise ValidationError("Job name cannot be empty.")
        if self.max_retries < 0:
            raise ValidationError("Retry count cannot be negative.")
        if self.timeout_seconds <= 0:
            raise ValidationError("Timeout must be positive.")


@dataclass
class PipelineContext:
    pipeline_id: str
    commit_sha: str
    branch: str
    artifacts: dict[str, Artifact] = field(default_factory=dict)
    metadata: dict[str, Any] = field(default_factory=dict)
    deployment_history: list[dict[str, Any]] = field(default_factory=list)


@dataclass
class DeploymentPolicy:
    environment: Environment
    required_stages: set[Stage]
    require_approval: bool
    allowed_branches: set[str]
    required_approvers: set[str] = field(default_factory=set)

    def validate(self, branch: str, completed: set[Stage]) -> None:
        if branch not in self.allowed_branches:
            raise ValidationError(
                f"Branch {branch!r} cannot deploy to "
                f"{self.environment.value}."
            )

        missing = self.required_stages - completed
        if missing:
            raise ValidationError(
                f"Required stages incomplete: "
                f"{sorted(s.value for s in missing)}"
            )


class Pipeline:
    def __init__(self, context: PipelineContext):
        self.context = context
        self.jobs: dict[str, Job] = {}
        self.status = PipelineStatus.CREATED
        self.events: list[dict[str, Any]] = []
        self.completed_stages: set[Stage] = set()

    def add_job(self, job: Job) -> None:
        if job.name in self.jobs:
            raise ValidationError(f"Duplicate job: {job.name}")

        self.jobs[job.name] = job

    def validate_graph(self) -> list[str]:
        indegree = {name: 0 for name in self.jobs}
        graph: dict[str, list[str]] = defaultdict(list)

        for name, job in self.jobs.items():
            for dependency in job.dependencies:
                if dependency not in self.jobs:
                    raise DependencyError(
                        f"Unknown dependency {dependency!r} "
                        f"for job {name!r}."
                    )

                graph[dependency].append(name)
                indegree[name] += 1

        queue = deque(
            name for name, degree in indegree.items()
            if degree == 0
        )

        ordered = []

        while queue:
            current = queue.popleft()
            ordered.append(current)

            for dependent in graph[current]:
                indegree[dependent] -= 1
                if indegree[dependent] == 0:
                    queue.append(dependent)

        if len(ordered) != len(self.jobs):
            raise DependencyError("Pipeline contains a dependency cycle.")

        return ordered

    def record_event(self, event: str, job: str | None = None):
        self.events.append({
            "timestamp": time.time(),
            "event": event,
            "job": job,
            "pipeline_id": self.context.pipeline_id,
        })

    def execute_job(self, job: Job) -> bool:
        job.status = JobStatus.RUNNING
        self.record_event("job_started", job.name)

        started = time.monotonic()

        for attempt in range(job.max_retries + 1):
            job.attempts = attempt + 1

            try:
                result = job.action(self.context)

                elapsed = time.monotonic() - started

                if elapsed > job.timeout_seconds:
                    raise ExecutionError(
                        f"Job exceeded timeout of "
                        f"{job.timeout_seconds} seconds."
                    )

                job.result = result
                job.status = JobStatus.SUCCESS
                job.duration = elapsed
                job.error = None

                self.completed_stages.add(job.stage)
                self.record_event("job_succeeded", job.name)

                logger.info(
                    "Job %s succeeded on attempt %s",
                    job.name,
                    job.attempts,
                )
                return True

            except Exception as exc:
                job.error = str(exc)

                logger.warning(
                    "Job %s failed on attempt %s: %s",
                    job.name,
                    job.attempts,
                    exc,
                )

        job.status = JobStatus.FAILED
        job.duration = time.monotonic() - started
        self.record_event("job_failed", job.name)
        return False

    def run(self) -> PipelineStatus:
        if self.status != PipelineStatus.CREATED:
            raise ExecutionError("Pipeline can only run once.")

        ordered = self.validate_graph()
        self.status = PipelineStatus.RUNNING
        self.record_event("pipeline_started")

        for name in ordered:
            job = self.jobs[name]

            failed_dependencies = [
                dependency
                for dependency in job.dependencies
                if self.jobs[dependency].status != JobStatus.SUCCESS
            ]

            if failed_dependencies:
                job.status = JobStatus.SKIPPED
                job.error = (
                    "Blocked by dependencies: "
                    + ", ".join(failed_dependencies)
                )
                self.record_event("job_skipped", name)
                continue

            if not self.execute_job(job):
                # Independent jobs may continue only when the DAG
                # explicitly allows it. This simulator uses fail-fast.
                for remaining in ordered[ordered.index(name) + 1:]:
                    pending = self.jobs[remaining]
                    if pending.status == JobStatus.PENDING:
                        pending.status = JobStatus.SKIPPED
                        pending.error = "Pipeline stopped after failure."

                self.status = PipelineStatus.FAILED
                self.record_event("pipeline_failed")
                return self.status

        self.status = PipelineStatus.SUCCESS
        self.record_event("pipeline_succeeded")
        return self.status

    def report(self) -> dict[str, Any]:
        return {
            "pipeline_id": self.context.pipeline_id,
            "commit_sha": self.context.commit_sha,
            "branch": self.context.branch,
            "status": self.status.value,
            "jobs": {
                name: {
                    "stage": job.stage.value,
                    "status": job.status.value,
                    "attempts": job.attempts,
                    "duration_seconds": round(job.duration, 6),
                    "error": job.error,
                }
                for name, job in self.jobs.items()
            },
            "artifacts": {
                name: {
                    "version": artifact.version,
                    "checksum": artifact.checksum,
                    "valid": artifact.verify(),
                }
                for name, artifact in self.context.artifacts.items()
            },
            "events": self.events,
        }


class DeploymentService:
    def __init__(self):
        self.deployments: dict[Environment, Artifact] = {}

    def deploy(
        self,
        context: PipelineContext,
        pipeline: Pipeline,
        artifact_name: str,
        policy: DeploymentPolicy,
        approvers: set[str] | None = None,
    ) -> dict[str, Any]:

        policy.validate(
            context.branch,
            pipeline.completed_stages,
        )

        artifact = context.artifacts.get(artifact_name)

        if artifact is None:
            raise ValidationError("Required artifact does not exist.")

        if not artifact.verify():
            raise ValidationError("Artifact integrity verification failed.")

        if policy.require_approval:
            approved = approvers or set()

            if not policy.required_approvers.issubset(approved):
                raise ApprovalError(
                    "Production deployment requires all designated "
                    "approvers."
                )

        deployment = {
            "deployment_id": str(uuid.uuid4()),
            "environment": policy.environment.value,
            "artifact": artifact.name,
            "version": artifact.version,
            "commit_sha": context.commit_sha,
            "status": "deployed",
            "timestamp": time.time(),
        }

        self.deployments[policy.environment] = artifact
        context.deployment_history.append(deployment)

        return deployment


def build_action(context: PipelineContext) -> dict[str, str]:
    source = (
        f"application:{context.commit_sha}:"
        f"branch:{context.branch}"
    )

    context.metadata["build_source"] = source

    return {
        "compiler": "python-build-simulator",
        "result": "compiled",
    }


def unit_test_action(context: PipelineContext) -> dict[str, Any]:
    tests = {
        "test_configuration": True,
        "test_api_contract": True,
        "test_database_validation": True,
        "test_authentication": True,
    }

    failed = [name for name, passed in tests.items() if not passed]

    if failed:
        raise ExecutionError(f"Unit tests failed: {failed}")

    return {
        "total": len(tests),
        "passed": len(tests),
        "failed": 0,
    }


def integration_test_action(context: PipelineContext) -> dict[str, Any]:
    services = ["api", "database", "cache"]

    if len(services) != len(set(services)):
        raise ExecutionError("Duplicate integration service.")

    return {
        "services_verified": services,
        "result": "passed",
    }


def security_scan_action(context: PipelineContext) -> dict[str, Any]:
    findings = [
        {"severity": "low", "count": 1},
        {"severity": "medium", "count": 0},
        {"severity": "high", "count": 0},
        {"severity": "critical", "count": 0},
    ]

    blockers = sum(
        finding["count"]
        for finding in findings
        if finding["severity"] in {"high", "critical"}
    )

    if blockers:
        raise ExecutionError("Security policy violation.")

    context.metadata["security_scan"] = findings
    return {"result": "passed", "findings": findings}


def package_action(context: PipelineContext) -> Artifact:
    artifact = Artifact.create(
        name="enterprise-api",
        version="1.4.0",
        content=(
            f"application-build:{context.commit_sha}:"
            f"release:1.4.0"
        ),
    )

    context.artifacts[artifact.name] = artifact
    return artifact


def create_pipeline(branch: str = "main") -> Pipeline:
    context = PipelineContext(
        pipeline_id=str(uuid.uuid4()),
        commit_sha="a8f91c2d73e4b5a6",
        branch=branch,
    )

    pipeline = Pipeline(context)

    pipeline.add_job(Job(
        "build",
        Stage.BUILD,
        build_action,
        timeout_seconds=10,
    ))

    pipeline.add_job(Job(
        "unit_tests",
        Stage.TEST,
        unit_test_action,
        dependencies=["build"],
    ))

    pipeline.add_job(Job(
        "integration_tests",
        Stage.TEST,
        integration_test_action,
        dependencies=["unit_tests"],
    ))

    pipeline.add_job(Job(
        "security_scan",
        Stage.SECURITY,
        security_scan_action,
        dependencies=["build"],
    ))

    pipeline.add_job(Job(
        "package",
        Stage.PACKAGE,
        package_action,
        dependencies=[
            "integration_tests",
            "security_scan",
        ],
    ))

    return pipeline


def demonstrate_failure_handling() -> None:
    context = PipelineContext(
        pipeline_id="failure-example",
        commit_sha="badc0ffee1234567",
        branch="feature/broken",
    )

    pipeline = Pipeline(context)

    pipeline.add_job(Job(
        "build",
        Stage.BUILD,
        lambda ctx: (_ for _ in ()).throw(
            ExecutionError("Compiler error: invalid source.")
        ),
        max_retries=1,
    ))

    pipeline.add_job(Job(
        "tests",
        Stage.TEST,
        unit_test_action,
        dependencies=["build"],
    ))

    result = pipeline.run()

    assert result == PipelineStatus.FAILED
    assert pipeline.jobs["tests"].status == JobStatus.SKIPPED


def main() -> None:
    pipeline = create_pipeline("main")
    result = pipeline.run()

    print("\nPIPELINE REPORT")
    print(json.dumps(pipeline.report(), indent=2))

    assert result == PipelineStatus.SUCCESS

    service = DeploymentService()

    staging_policy = DeploymentPolicy(
        environment=Environment.STAGING,
        required_stages={
            Stage.BUILD,
            Stage.TEST,
            Stage.SECURITY,
            Stage.PACKAGE,
        },
        require_approval=False,
        allowed_branches={"main", "release/1.4"},
    )

    staging = service.deploy(
        pipeline.context,
        pipeline,
        "enterprise-api",
        staging_policy,
    )

    print("\nSTAGING DEPLOYMENT")
    print(json.dumps(staging, indent=2))

    production_policy = DeploymentPolicy(
        environment=Environment.PRODUCTION,
        required_stages={
            Stage.BUILD,
            Stage.TEST,
            Stage.SECURITY,
            Stage.PACKAGE,
        },
        require_approval=True,
        allowed_branches={"main"},
        required_approvers={"release-manager", "security-lead"},
    )

    try:
        production = service.deploy(
            pipeline.context,
            pipeline,
            "enterprise-api",
            production_policy,
            approvers={"release-manager"},
        )
    except ApprovalError as exc:
        print(f"\nPRODUCTION DEPLOYMENT BLOCKED: {exc}")

    production = service.deploy(
        pipeline.context,
        pipeline,
        "enterprise-api",
        production_policy,
        approvers={"release-manager", "security-lead"},
    )

    print("\nPRODUCTION DEPLOYMENT")
    print(json.dumps(production, indent=2))

    demonstrate_failure_handling()

    print("\nALL ASSERTIONS PASSED")


if __name__ == "__main__":
    main()
