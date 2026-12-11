import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.stream.Collectors;

/**
 * CI/CD enterprise governance and release management.
 *
 * Java 17.
 * No third-party dependencies.
 *
 * Models:
 * - Immutable release metadata
 * - Typed pipeline stages
 * - DAG validation and scheduling
 * - Quality and security gates
 * - Repository governance
 * - Branch protection
 * - Approval policies
 * - Artifact provenance
 * - Environment-specific deployment
 * - Audit events
 */
public class CICDEnterprise {

    enum Stage {
        BUILD, UNIT_TEST, INTEGRATION_TEST,
        SECURITY_SCAN, PACKAGE, RELEASE_VERIFICATION
    }

    enum JobStatus {
        PENDING, RUNNING, SUCCESS, FAILED, SKIPPED
    }

    enum Environment {
        DEVELOPMENT, STAGING, PRODUCTION
    }

    enum ReviewDecision {
        APPROVED, CHANGES_REQUESTED, COMMENTED
    }

    enum DeploymentStatus {
        REQUESTED, APPROVED, DEPLOYED, FAILED, ROLLED_BACK
    }

    enum MergeStrategy {
        MERGE_COMMIT, SQUASH, REBASE
    }

    static class DomainException extends RuntimeException {
        DomainException(String message) {
            super(message);
        }
    }

    static class PolicyViolation extends DomainException {
        PolicyViolation(String message) {
            super(message);
        }
    }

    record Commit(
        String sha,
        String message,
        String author,
        Instant committedAt
    ) {
        Commit {
            Objects.requireNonNull(sha);
            Objects.requireNonNull(message);
            Objects.requireNonNull(author);
            Objects.requireNonNull(committedAt);

            if (!sha.matches("[a-fA-F0-9]{7,64}")) {
                throw new DomainException("Invalid commit SHA.");
            }

            if (message.isBlank() || author.isBlank()) {
                throw new DomainException("Invalid commit metadata.");
            }
        }
    }

    record Artifact(
        String name,
        String version,
        String checksum,
        String sourceCommit,
        Instant createdAt
    ) {
        Artifact {
            if (name == null || name.isBlank() ||
                version == null || version.isBlank() ||
                checksum == null || checksum.isBlank()) {
                throw new DomainException("Invalid artifact metadata.");
            }

            Objects.requireNonNull(sourceCommit);
            Objects.requireNonNull(createdAt);
        }
    }

    record StatusCheck(
        String name,
        boolean required,
        boolean completed,
        boolean passed,
        String details
    ) {
        StatusCheck {
            if (name == null || name.isBlank()) {
                throw new DomainException("Check name required.");
            }
        }
    }

    record ReviewComment(
        String id,
        String reviewer,
        String filePath,
        int lineNumber,
        String body,
        boolean resolved
    ) {
        ReviewComment {
            if (id == null || reviewer == null ||
                filePath == null || body == null ||
                body.isBlank() || lineNumber < 1) {
                throw new DomainException("Invalid review comment.");
            }
        }
    }

    record Review(
        String reviewer,
        boolean eligible,
        ReviewDecision decision,
        boolean dismissed,
        boolean stale,
        Instant submittedAt
    ) {
        Review {
            if (reviewer == null || reviewer.isBlank()) {
                throw new DomainException("Reviewer is required.");
            }

            Objects.requireNonNull(decision);
            Objects.requireNonNull(submittedAt);
        }

        boolean countsAsApproval(boolean dismissStale) {
            return eligible &&
                !dismissed &&
                decision == ReviewDecision.APPROVED &&
                !(dismissStale && stale);
        }
    }

    record ApprovalRule(
        int requiredApprovals,
        boolean requireCodeOwner,
        Set<String> codeOwners,
        boolean dismissStaleApprovals
    ) {
        ApprovalRule {
            if (requiredApprovals < 0 || requiredApprovals > 20) {
                throw new DomainException("Invalid approval threshold.");
            }

            codeOwners = Set.copyOf(codeOwners);

            if (requireCodeOwner && codeOwners.isEmpty()) {
                throw new DomainException("Code-owner list is required.");
            }
        }
    }

    record ProtectionPolicy(
        String branch,
        ApprovalRule approvalRule,
        Set<String> requiredChecks,
        boolean requireResolvedConversations,
        boolean requireLinearHistory,
        boolean blockDirectPush,
        boolean blockForcePush,
        boolean blockDeletion,
        boolean allowAdministratorBypass,
        boolean allowAuthorizedBypass
    ) {
        ProtectionPolicy {
            if (branch == null || branch.isBlank()) {
                throw new DomainException("Protected branch required.");
            }

            Objects.requireNonNull(approvalRule);
            requiredChecks = Set.copyOf(requiredChecks);
        }
    }

    record PullRequestSnapshot(
        int id,
        String title,
        String sourceBranch,
        String targetBranch,
        List<Commit> commits,
        List<Review> reviews,
        List<ReviewComment> comments,
        List<StatusCheck> checks,
        boolean draft,
        boolean open,
        boolean mergeConflict,
        boolean baseSynchronized,
        boolean conversationsResolved,
        MergeStrategy mergeStrategy
    ) {
        PullRequestSnapshot {
            if (id <= 0 || title == null || title.isBlank()) {
                throw new DomainException("Invalid Pull Request.");
            }

            if (sourceBranch == null || targetBranch == null ||
                sourceBranch.equals(targetBranch)) {
                throw new DomainException("Invalid branch relationship.");
            }

            commits = List.copyOf(commits);
            reviews = List.copyOf(reviews);
            comments = List.copyOf(comments);
            checks = List.copyOf(checks);

            if (commits.isEmpty()) {
                throw new DomainException("Pull Request requires commits.");
            }

            Objects.requireNonNull(mergeStrategy);
        }
    }

    record Eligibility(
        boolean eligible,
        List<String> blockers,
        int validApprovals
    ) {
        Eligibility {
            blockers = List.copyOf(blockers);
        }
    }

    record AuditEvent(
        UUID id,
        String type,
        String actor,
        String subject,
        Instant timestamp,
        Map<String, String> attributes
    ) {
        AuditEvent {
            attributes = Map.copyOf(attributes);
        }
    }

    record Deployment(
        UUID id,
        String artifactName,
        String version,
        Environment environment,
        String commit,
        DeploymentStatus status,
        Instant timestamp
    ) {}

    interface JobAction {
        String execute() throws Exception;
    }

    static final class PipelineJob {
        private final String id;
        private final Stage stage;
        private final List<String> dependencies;
        private final JobAction action;
        private final int maxRetries;

        private JobStatus status = JobStatus.PENDING;
        private int attempts;
        private String result;
        private String error;

        PipelineJob(
            String id,
            Stage stage,
            List<String> dependencies,
            JobAction action,
            int maxRetries
        ) {
            if (id == null || id.isBlank() || maxRetries < 0) {
                throw new DomainException("Invalid pipeline job.");
            }

            this.id = id;
            this.stage = Objects.requireNonNull(stage);
            this.dependencies = List.copyOf(dependencies);
            this.action = Objects.requireNonNull(action);
            this.maxRetries = maxRetries;
        }

        String id() {
            return id;
        }

        Stage stage() {
            return stage;
        }

        List<String> dependencies() {
            return dependencies;
        }

        JobStatus status() {
            return status;
        }
    }

    static final class PipelineEngine {
        private final Map<String, PipelineJob> jobs =
            new LinkedHashMap<>();

        private final Set<Stage> completedStages =
            new LinkedHashSet<>();

        private final List<AuditEvent> audit = new ArrayList<>();

        private void event(String type, String subject) {
            audit.add(new AuditEvent(
                UUID.randomUUID(),
                type,
                "pipeline-engine",
                subject,
                Instant.now(),
                Map.of()
            ));
        }

        void addJob(PipelineJob job) {
            if (jobs.putIfAbsent(job.id(), job) != null) {
                throw new DomainException("Duplicate pipeline job.");
            }
        }

        List<String> validateAndOrder() {
            Map<String, Integer> indegree = new HashMap<>();
            Map<String, List<String>> graph = new HashMap<>();

            jobs.keySet().forEach(id -> {
                indegree.put(id, 0);
                graph.put(id, new ArrayList<>());
            });

            for (PipelineJob job : jobs.values()) {
                Set<String> unique = new HashSet<>();

                for (String dependency : job.dependencies()) {
                    if (!jobs.containsKey(dependency)) {
                        throw new DomainException(
                            "Unknown dependency: " + dependency
                        );
                    }

                    if (!unique.add(dependency)) {
                        throw new DomainException(
                            "Duplicate dependency in " + job.id()
                        );
                    }

                    graph.get(dependency).add(job.id());
                    indegree.merge(job.id(), 1, Integer::sum);
                }
            }

            Deque<String> queue = new ArrayDeque<>();

            indegree.forEach((id, degree) -> {
                if (degree == 0) queue.addLast(id);
            });

            List<String> order = new ArrayList<>();

            while (!queue.isEmpty()) {
                String current = queue.removeFirst();
                order.add(current);

                for (String next : graph.get(current)) {
                    int degree = indegree.merge(next, -1, Integer::sum);

                    if (degree == 0) queue.addLast(next);
                }
            }

            if (order.size() != jobs.size()) {
                throw new DomainException("Pipeline contains a cycle.");
            }

            return List.copyOf(order);
        }

        private boolean execute(PipelineJob job) {
            job.status = JobStatus.RUNNING;
            event("JOB_STARTED", job.id());

            for (int attempt = 0; attempt <= job.maxRetries; attempt++) {
                job.attempts++;

                try {
                    job.result = job.action.execute();
                    job.status = JobStatus.SUCCESS;
                    completedStages.add(job.stage);
                    event("JOB_SUCCEEDED", job.id());
                    return true;
                } catch (Exception exception) {
                    job.error = exception.getMessage();
                    event("JOB_ATTEMPT_FAILED", job.id());
                }
            }

            job.status = JobStatus.FAILED;
            event("JOB_FAILED", job.id());
            return false;
        }

        boolean run() {
            List<String> order = validateAndOrder();

            event("PIPELINE_STARTED", "pipeline");

            for (int index = 0; index < order.size(); index++) {
                PipelineJob job = jobs.get(order.get(index));

                boolean dependencyFailed =
                    job.dependencies().stream()
                        .anyMatch(dependency ->
                            jobs.get(dependency).status != JobStatus.SUCCESS
                        );

                if (dependencyFailed) {
                    job.status = JobStatus.SKIPPED;
                    event("JOB_SKIPPED", job.id());
                    continue;
                }

                if (!execute(job)) {
                    for (int remaining = index + 1;
                         remaining < order.size();
                         remaining++) {
                        PipelineJob pending = jobs.get(order.get(remaining));

                        if (pending.status == JobStatus.PENDING) {
                            pending.status = JobStatus.SKIPPED;
                        }
                    }

                    event("PIPELINE_FAILED", "pipeline");
                    return false;
                }
            }

            event("PIPELINE_SUCCEEDED", "pipeline");
            return true;
        }

        Set<Stage> completedStages() {
            return Collections.unmodifiableSet(completedStages);
        }

        List<AuditEvent> audit() {
            return List.copyOf(audit);
        }
    }

    static final class GovernanceService {

        Eligibility evaluate(
            PullRequestSnapshot pr,
            ProtectionPolicy policy,
            boolean administrator,
            boolean authorizedBypass
        ) {
            List<String> blockers = new ArrayList<>();

            if (!pr.open()) blockers.add("Pull Request is closed.");
            if (pr.draft()) blockers.add("Pull Request is a draft.");
            if (pr.mergeConflict()) blockers.add("Merge conflict exists.");
            if (!pr.baseSynchronized()) {
                blockers.add("Target branch is not synchronized.");
            }

            if (
                policy.requireResolvedConversations() &&
                !pr.conversationsResolved()
            ) {
                blockers.add("Unresolved review conversations.");
            }

            for (String required : policy.requiredChecks()) {
                boolean passed = pr.checks().stream().anyMatch(check ->
                    check.name().equals(required) &&
                    check.completed() &&
                    check.passed()
                );

                if (!passed) {
                    blockers.add("Missing or failing check: " + required);
                }
            }

            ApprovalRule rule = policy.approvalRule();

            Set<String> approvers = pr.reviews().stream()
                .filter(review ->
                    review.countsAsApproval(rule.dismissStaleApprovals())
                )
                .map(Review::reviewer)
                .collect(Collectors.toCollection(LinkedHashSet::new));

            if (approvers.size() < rule.requiredApprovals()) {
                blockers.add("Insufficient eligible approvals.");
            }

            if (
                rule.requireCodeOwner() &&
                approvers.stream().noneMatch(rule.codeOwners()::contains)
            ) {
                blockers.add("Code-owner approval is missing.");
            }

            boolean changesRequested = pr.reviews().stream()
                .anyMatch(review ->
                    review.eligible() &&
                    !review.dismissed() &&
                    review.decision() == ReviewDecision.CHANGES_REQUESTED
                );

            if (changesRequested) {
                blockers.add("Changes requested by an eligible reviewer.");
            }

            if (
                policy.requireLinearHistory() &&
                pr.mergeStrategy() == MergeStrategy.MERGE_COMMIT
            ) {
                blockers.add("Merge strategy violates linear history.");
            }

            boolean bypass =
                (administrator && policy.allowAdministratorBypass()) ||
                (authorizedBypass && policy.allowAuthorizedBypass());

            if (bypass) {
                // The audit layer must record every governance override.
                boolean structurallyValid = pr.open() && !pr.draft();
                return new Eligibility(
                    structurallyValid,
                    structurallyValid
                        ? List.of()
                        : List.of("Invalid Pull Request state."),
                    approvers.size()
                );
            }

            return new Eligibility(
                blockers.isEmpty(),
                blockers,
                approvers.size()
            );
        }
    }

    static final class DeploymentPolicy {
        private final Environment environment;
        private final Set<String> allowedBranches;
        private final Set<Stage> requiredStages;
        private final Set<String> requiredApprovers;

        DeploymentPolicy(
            Environment environment,
            Set<String> allowedBranches,
            Set<Stage> requiredStages,
            Set<String> requiredApprovers
        ) {
            this.environment = Objects.requireNonNull(environment);
            this.allowedBranches = Set.copyOf(allowedBranches);
            this.requiredStages = Set.copyOf(requiredStages);
            this.requiredApprovers = Set.copyOf(requiredApprovers);
        }

        void validate(
            String branch,
            Set<Stage> completedStages,
            Set<String> approvals
        ) {
            if (!allowedBranches.contains(branch)) {
                throw new PolicyViolation("Branch not permitted.");
            }

            if (!completedStages.containsAll(requiredStages)) {
                throw new PolicyViolation("Required pipeline stages incomplete.");
            }

            if (!approvals.containsAll(requiredApprovers)) {
                throw new PolicyViolation("Required release approvals missing.");
            }
        }
    }

    static final class DeploymentService {
        private final Map<Environment, Deployment> active =
            new HashMap<>();

        Deployment deploy(
            String branch,
            String commit,
            Artifact artifact,
            PipelineEngine pipeline,
            DeploymentPolicy policy,
            Set<String> approvals
        ) {
            policy.validate(
                branch,
                pipeline.completedStages(),
                approvals
            );

            if (!artifact.sourceCommit().equals(commit)) {
                throw new PolicyViolation(
                    "Artifact provenance does not match release commit."
                );
            }

            Deployment deployment = new Deployment(
                UUID.randomUUID(),
                artifact.name(),
                artifact.version(),
                policy.environment,
                commit,
                DeploymentStatus.DEPLOYED,
                Instant.now()
            );

            active.put(policy.environment, deployment);
            return deployment;
        }

        Optional<Deployment> activeDeployment(Environment environment) {
            return Optional.ofNullable(active.get(environment));
        }
    }

    static String checksum(String value) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] hash = digest.digest(
                value.getBytes(StandardCharsets.UTF_8)
            );

            StringBuilder result = new StringBuilder();

            for (byte item : hash) {
                result.append(String.format("%02x", item));
            }

            return result.toString();
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException(exception);
        }
    }

    public static void main(String[] args) {
        PipelineEngine pipeline = new PipelineEngine();

        pipeline.addJob(new PipelineJob(
            "build",
            Stage.BUILD,
            List.of(),
            () -> "Build completed",
            1
        ));

        pipeline.addJob(new PipelineJob(
            "unit-tests",
            Stage.UNIT_TEST,
            List.of("build"),
            () -> "120 unit tests passed",
            0
        ));

        pipeline.addJob(new PipelineJob(
            "integration-tests",
            Stage.INTEGRATION_TEST,
            List.of("build"),
            () -> "API and database integration passed",
            0
        ));

        pipeline.addJob(new PipelineJob(
            "security-scan",
            Stage.SECURITY_SCAN,
            List.of("build"),
            () -> "No critical vulnerabilities",
            1
        ));

        pipeline.addJob(new PipelineJob(
            "package",
            Stage.PACKAGE,
            List.of(
                "unit-tests",
                "integration-tests",
                "security-scan"
            ),
            () -> "enterprise-api:4.0.0",
            0
        ));

        pipeline.addJob(new PipelineJob(
            "release-verification",
            Stage.RELEASE_VERIFICATION,
            List.of("package"),
            () -> "Artifact provenance verified",
            0
        ));

        if (!pipeline.run()) {
            throw new DomainException("Pipeline execution failed.");
        }

        System.out.println("PIPELINE AUDIT");

        pipeline.audit().forEach(event ->
            System.out.println(
                event.timestamp() + " | " +
                event.type() + " | " +
                event.subject()
            )
        );

        Instant now = Instant.now();

        PullRequestSnapshot pr = new PullRequestSnapshot(
            501,
            "Implement enterprise payment service",
            "feature/payment",
            "main",
            List.of(new Commit(
                "a8f91c2d73e4b5a6",
                "Implement payment API",
                "developer-01",
                now
            )),
            List.of(
                new Review(
                    "reviewer-01", true,
                    ReviewDecision.APPROVED,
                    false, false, now
                ),
                new Review(
                    "reviewer-02", true,
                    ReviewDecision.APPROVED,
                    false, false, now
                ),
                new Review(
                    "security-lead", true,
                    ReviewDecision.APPROVED,
                    false, false, now
                )
            ),
            List.of(
                new ReviewComment(
                    "comment-01",
                    "reviewer-01",
                    "src/PaymentService.java",
                    42,
                    "Validate transaction amount.",
                    true
                )
            ),
            List.of(
                new StatusCheck("build", true, true, true, "Passed"),
                new StatusCheck("unit-tests", true, true, true, "Passed"),
                new StatusCheck(
                    "integration-tests", true, true, true, "Passed"
                ),
                new StatusCheck(
                    "security-scan", true, true, true, "Passed"
                )
            ),
            false,
            true,
            false,
            true,
            true,
            MergeStrategy.SQUASH
        );

        ApprovalRule approvalRule = new ApprovalRule(
            2,
            true,
            Set.of("security-lead"),
            true
        );

        ProtectionPolicy protection = new ProtectionPolicy(
            "main",
            approvalRule,
            Set.of(
                "build",
                "unit-tests",
                "integration-tests",
                "security-scan"
            ),
            true,
            true,
            true,
            true,
            true,
            false,
            false
        );

        GovernanceService governance = new GovernanceService();

        Eligibility eligibility = governance.evaluate(
            pr,
            protection,
            false,
            false
        );

        System.out.println("\nMERGE ELIGIBILITY");
        System.out.println("Eligible: " + eligibility.eligible());
        System.out.println("Approvals: " + eligibility.validApprovals());

        eligibility.blockers().forEach(System.out::println);

        if (!eligibility.eligible()) {
            throw new PolicyViolation("Repository merge blocked.");
        }

        String commit = pr.commits().getLast().sha();

        Artifact artifact = new Artifact(
            "enterprise-payment-api",
            "4.0.0",
            checksum("enterprise-payment-api:4.0.0:" + commit),
            commit,
            now
        );

        DeploymentPolicy stagingPolicy = new DeploymentPolicy(
            Environment.STAGING,
            Set.of("main", "release/4.0"),
            Set.of(
                Stage.BUILD,
                Stage.UNIT_TEST,
                Stage.INTEGRATION_TEST,
                Stage.SECURITY_SCAN,
                Stage.PACKAGE,
                Stage.RELEASE_VERIFICATION
            ),
            Set.of()
        );

        DeploymentPolicy productionPolicy = new DeploymentPolicy(
            Environment.PRODUCTION,
            Set.of("main"),
            stagingPolicy.requiredStages,
            Set.of("release-manager", "security-lead")
        );

        DeploymentService deploymentService = new DeploymentService();

        Deployment staging = deploymentService.deploy(
            "main",
            commit,
            artifact,
            pipeline,
            stagingPolicy,
            Set.of()
        );

        System.out.println("\nSTAGING DEPLOYMENT");
        System.out.println(staging);

        try {
            deploymentService.deploy(
                "main",
                commit,
                artifact,
                pipeline,
                productionPolicy,
                Set.of("release-manager")
            );
        } catch (PolicyViolation exception) {
            System.out.println(
                "\nPRODUCTION BLOCKED: " + exception.getMessage()
            );
        }

        Deployment production = deploymentService.deploy(
            "main",
            commit,
            artifact,
            pipeline,
            productionPolicy,
            Set.of("release-manager", "security-lead")
        );

        System.out.println("\nPRODUCTION DEPLOYMENT");
        System.out.println(production);

        System.out.println("\nALL ENTERPRISE GOVERNANCE CHECKS PASSED");
    }
}
