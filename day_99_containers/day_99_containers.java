import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

/*
 * Docker Images and Containers
 *
 * Java 17 enterprise container governance implementation.
 *
 * Features:
 * - Immutable image and image-layer models
 * - Content digest validation
 * - Container lifecycle state machine
 * - Enterprise deployment admission policies
 * - Approval and automated verification requirements
 * - Resource allocation
 * - Network and volume management
 * - Container health
 * - Restart policies
 * - Audit history
 * - Typed exceptions and immutable reports
 */

public class ContainerGovernance {

    enum ContainerState {
        CREATED,
        RUNNING,
        PAUSED,
        STOPPED,
        FAILED,
        REMOVED
    }

    enum RestartPolicy {
        NO,
        ALWAYS,
        ON_FAILURE,
        UNLESS_STOPPED
    }

    enum Severity {
        LOW,
        MEDIUM,
        HIGH,
        CRITICAL
    }

    enum CheckState {
        PENDING,
        PASSED,
        FAILED
    }

    static class GovernanceException extends RuntimeException {
        GovernanceException(String message) {
            super(message);
        }
    }

    static class ValidationException extends GovernanceException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class ResourceException extends GovernanceException {
        ResourceException(String message) {
            super(message);
        }
    }

    static class StateTransitionException extends GovernanceException {
        StateTransitionException(String message) {
            super(message);
        }
    }

    static class PolicyViolationException extends GovernanceException {
        PolicyViolationException(String message) {
            super(message);
        }
    }

    static class NotFoundException extends GovernanceException {
        NotFoundException(String message) {
            super(message);
        }
    }

    static void validateName(String value, String field) {
        if (
            value == null ||
            !value.matches("[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}")
        ) {
            throw new ValidationException("Invalid " + field);
        }
    }

    record ImageLayer(
        String name,
        String digest,
        long sizeBytes
    ) {
        ImageLayer {
            validateName(name, "layer name");

            if (
                digest == null ||
                digest.isBlank() ||
                sizeBytes < 0
            ) {
                throw new ValidationException("Invalid image layer");
            }
        }
    }

    record ContainerImage(
        String name,
        String tag,
        String digest,
        String architecture,
        Severity severity,
        int vulnerabilityCount,
        List<ImageLayer> layers,
        Instant createdAt
    ) {
        ContainerImage {
            validateName(name.replace("/", "-"), "image name");
            validateName(tag, "image tag");

            if (
                digest == null ||
                digest.isBlank() ||
                vulnerabilityCount < 0 ||
                severity == null ||
                !Set.of("amd64", "arm64").contains(architecture)
            ) {
                throw new ValidationException("Invalid image metadata");
            }

            layers = List.copyOf(layers);

            if (layers.isEmpty()) {
                throw new ValidationException(
                    "An image must contain layers"
                );
            }

            Objects.requireNonNull(createdAt);
        }

        String reference() {
            return name + ":" + tag;
        }

        long sizeBytes() {
            return layers.stream()
                .mapToLong(ImageLayer::sizeBytes)
                .sum();
        }
    }

    record ResourceLimits(
        double cpuCores,
        int memoryMB
    ) {
        ResourceLimits {
            if (
                !Double.isFinite(cpuCores) ||
                cpuCores <= 0 ||
                cpuCores > 64 ||
                memoryMB < 16 ||
                memoryMB > 1048576
            ) {
                throw new ValidationException(
                    "Invalid container resource limits"
                );
            }
        }
    }

    record PortMapping(
        int hostPort,
        int containerPort,
        String protocol
    ) {
        PortMapping {
            if (
                hostPort < 1 ||
                hostPort > 65535 ||
                containerPort < 1 ||
                containerPort > 65535 ||
                !Set.of("tcp", "udp").contains(protocol)
            ) {
                throw new ValidationException("Invalid port mapping");
            }
        }
    }

    record SecurityConfiguration(
        boolean privileged,
        boolean runsAsRoot,
        boolean readOnlyRoot,
        boolean digestPinned
    ) {}

    record Approval(
        String reviewer,
        boolean approved,
        Instant timestamp,
        String comment
    ) {
        Approval {
            validateName(reviewer, "reviewer");
            Objects.requireNonNull(timestamp);

            if (comment == null || comment.length() > 2000) {
                throw new ValidationException("Invalid approval comment");
            }
        }
    }

    record StatusCheck(
        String name,
        CheckState state
    ) {
        StatusCheck {
            validateName(name, "status check");
            Objects.requireNonNull(state);
        }
    }

    record EligibilityResult(
        boolean eligible,
        List<String> violations
    ) {
        EligibilityResult {
            violations = List.copyOf(violations);
        }
    }

    record AuditEvent(
        Instant timestamp,
        String action,
        String resource,
        String details
    ) {}

    record GovernanceReport(
        int totalContainers,
        int runningContainers,
        double usedCPU,
        double totalCPU,
        int usedMemoryMB,
        int totalMemoryMB,
        int registeredImages,
        int volumes,
        int networks
    ) {}

    static final class ContainerRecord {

        private final String id;
        private final String name;
        private final ContainerImage image;
        private final ResourceLimits resources;
        private final List<PortMapping> ports;
        private final Map<String, String> environment;
        private final List<String> volumes;
        private final RestartPolicy restartPolicy;

        private ContainerState state = ContainerState.CREATED;
        private String health = "starting";
        private int restartCount;
        private int exitCode;

        private final List<Approval> approvals = new ArrayList<>();
        private final Map<String, StatusCheck> checks = new HashMap<>();

        ContainerRecord(
            String name,
            ContainerImage image,
            ResourceLimits resources,
            List<PortMapping> ports,
            Map<String, String> environment,
            List<String> volumes,
            RestartPolicy restartPolicy
        ) {
            this.id = UUID.randomUUID().toString();
            this.name = name;
            this.image = image;
            this.resources = resources;
            this.ports = List.copyOf(ports);
            this.environment = Map.copyOf(environment);
            this.volumes = List.copyOf(volumes);
            this.restartPolicy = restartPolicy;
        }

        String id() {
            return id;
        }

        String name() {
            return name;
        }

        ContainerState state() {
            return state;
        }

        String health() {
            return health;
        }

        int restartCount() {
            return restartCount;
        }

        ResourceLimits resources() {
            return resources;
        }

        List<PortMapping> ports() {
            return ports;
        }
    }

    static final class ImageRegistry {

        private final Map<String, ContainerImage> images =
            new HashMap<>();

        void register(ContainerImage image) {
            Objects.requireNonNull(image);

            if (images.putIfAbsent(
                image.reference(),
                image
            ) != null) {
                throw new GovernanceException(
                    "Image reference already registered"
                );
            }
        }

        ContainerImage get(String reference) {
            ContainerImage image = images.get(reference);

            if (image == null) {
                throw new NotFoundException("Image not found: " + reference);
            }

            return image;
        }

        List<ContainerImage> list() {
            return List.copyOf(images.values());
        }
    }

    static final class ApprovalPolicy {

        private final int requiredApprovals;
        private final Set<String> eligibleReviewers;

        ApprovalPolicy(
            int requiredApprovals,
            Set<String> eligibleReviewers
        ) {
            if (requiredApprovals < 0) {
                throw new ValidationException(
                    "Required approvals cannot be negative"
                );
            }

            this.requiredApprovals = requiredApprovals;
            this.eligibleReviewers = Set.copyOf(eligibleReviewers);

            if (requiredApprovals > eligibleReviewers.size()) {
                throw new ValidationException(
                    "Approval requirement exceeds eligible reviewers"
                );
            }
        }

        List<String> evaluate(List<Approval> approvals) {
            List<String> violations = new ArrayList<>();

            Set<String> uniqueReviewers = new HashSet<>();

            int approved = 0;

            for (Approval approval : approvals) {
                if (!eligibleReviewers.contains(approval.reviewer())) {
                    violations.add(
                        "INELIGIBLE_REVIEWER:" + approval.reviewer()
                    );
                    continue;
                }

                if (!uniqueReviewers.add(approval.reviewer())) {
                    violations.add(
                        "DUPLICATE_APPROVAL:" + approval.reviewer()
                    );
                    continue;
                }

                if (approval.approved()) {
                    approved++;
                }
            }

            if (approved < requiredApprovals) {
                violations.add("INSUFFICIENT_APPROVALS");
            }

            return violations;
        }
    }

    static final class DeploymentPolicy {

        private final int maximumVulnerabilities;
        private final Severity maximumSeverity;
        private final Set<String> architectures;
        private final Set<Integer> allowedHostPorts;
        private final boolean prohibitPrivileged;
        private final boolean requireNonRoot;
        private final boolean requireReadOnlyRoot;
        private final boolean requireDigest;
        private final int minimumMemoryMB;

        DeploymentPolicy(
            int maximumVulnerabilities,
            Severity maximumSeverity,
            Set<String> architectures,
            Set<Integer> allowedHostPorts,
            boolean prohibitPrivileged,
            boolean requireNonRoot,
            boolean requireReadOnlyRoot,
            boolean requireDigest,
            int minimumMemoryMB
        ) {
            if (
                maximumVulnerabilities < 0 ||
                minimumMemoryMB < 16
            ) {
                throw new ValidationException("Invalid policy settings");
            }

            this.maximumVulnerabilities = maximumVulnerabilities;
            this.maximumSeverity = Objects.requireNonNull(maximumSeverity);
            this.architectures = Set.copyOf(architectures);
            this.allowedHostPorts = Set.copyOf(allowedHostPorts);
            this.prohibitPrivileged = prohibitPrivileged;
            this.requireNonRoot = requireNonRoot;
            this.requireReadOnlyRoot = requireReadOnlyRoot;
            this.requireDigest = requireDigest;
            this.minimumMemoryMB = minimumMemoryMB;
        }

        List<String> evaluate(
            ContainerImage image,
            ResourceLimits resources,
            List<PortMapping> ports,
            SecurityConfiguration security
        ) {
            List<String> violations = new ArrayList<>();

            if (image.vulnerabilityCount() > maximumVulnerabilities) {
                violations.add("VULNERABILITY_LIMIT_EXCEEDED");
            }

            if (
                image.severity().ordinal() >
                maximumSeverity.ordinal()
            ) {
                violations.add("SEVERITY_LIMIT_EXCEEDED");
            }

            if (!architectures.contains(image.architecture())) {
                violations.add("ARCHITECTURE_NOT_ALLOWED");
            }

            if (resources.memoryMB() < minimumMemoryMB) {
                violations.add("INSUFFICIENT_MEMORY_CONFIGURATION");
            }

            if (requireDigest && !security.digestPinned()) {
                violations.add("DIGEST_PINNING_REQUIRED");
            }

            if (prohibitPrivileged && security.privileged()) {
                violations.add("PRIVILEGED_EXECUTION_PROHIBITED");
            }

            if (requireNonRoot && security.runsAsRoot()) {
                violations.add("ROOT_EXECUTION_PROHIBITED");
            }

            if (
                requireReadOnlyRoot &&
                !security.readOnlyRoot()
            ) {
                violations.add("READ_ONLY_ROOT_REQUIRED");
            }

            for (PortMapping port : ports) {
                if (!allowedHostPorts.contains(port.hostPort())) {
                    violations.add(
                        "HOST_PORT_NOT_ALLOWED:" + port.hostPort()
                    );
                }
            }

            return violations;
        }
    }

    static final class ContainerService {

        private final ImageRegistry registry;
        private final DeploymentPolicy deploymentPolicy;
        private final ApprovalPolicy approvalPolicy;

        private final double totalCPU;
        private final int totalMemoryMB;

        private double usedCPU;
        private int usedMemoryMB;

        private final Map<String, ContainerRecord> containers =
            new HashMap<>();

        private final Map<String, String> names =
            new HashMap<>();

        private final Map<String, Map<String, String>> volumes =
            new HashMap<>();

        private final Map<String, Set<String>> networks =
            new HashMap<>();

        private final List<AuditEvent> audit = new ArrayList<>();

        ContainerService(
            ImageRegistry registry,
            DeploymentPolicy deploymentPolicy,
            ApprovalPolicy approvalPolicy,
            double totalCPU,
            int totalMemoryMB
        ) {
            this.registry = Objects.requireNonNull(registry);
            this.deploymentPolicy = Objects.requireNonNull(deploymentPolicy);
            this.approvalPolicy = Objects.requireNonNull(approvalPolicy);

            if (totalCPU <= 0 || totalMemoryMB <= 0) {
                throw new ValidationException("Invalid host capacity");
            }

            this.totalCPU = totalCPU;
            this.totalMemoryMB = totalMemoryMB;
        }

        private void record(String action, String resource, String details) {
            audit.add(new AuditEvent(
                Instant.now(),
                action,
                resource,
                details
            ));
        }

        void createVolume(String name) {
            validateName(name, "volume name");

            if (volumes.putIfAbsent(name, new HashMap<>()) != null) {
                throw new GovernanceException("Volume already exists");
            }

            record("VOLUME_CREATED", name, "Persistent storage initialized");
        }

        void writeVolume(String volume, String path, String value) {
            Map<String, String> data = volumes.get(volume);

            if (data == null) {
                throw new NotFoundException("Volume not found");
            }

            if (
                path == null ||
                !path.startsWith("/") ||
                path.contains("..")
            ) {
                throw new ValidationException("Invalid volume path");
            }

            data.put(path, value);
        }

        String readVolume(String volume, String path) {
            Map<String, String> data = volumes.get(volume);

            if (data == null || !data.containsKey(path)) {
                throw new NotFoundException("Volume data not found");
            }

            return data.get(path);
        }

        void createNetwork(String name) {
            validateName(name, "network name");

            if (networks.putIfAbsent(name, new HashSet<>()) != null) {
                throw new GovernanceException("Network already exists");
            }

            record("NETWORK_CREATED", name, "Network initialized");
        }

        ContainerRecord create(
            String name,
            String imageReference,
            ResourceLimits resources,
            List<PortMapping> ports,
            Map<String, String> environment,
            List<String> volumeNames,
            RestartPolicy restartPolicy,
            SecurityConfiguration security
        ) {
            validateName(name, "container name");

            if (names.containsKey(name)) {
                throw new GovernanceException("Duplicate container name");
            }

            ContainerImage image = registry.get(imageReference);

            for (Map.Entry<String, String> entry : environment.entrySet()) {
                if (
                    !entry.getKey().matches("[A-Za-z_][A-Za-z0-9_]*") ||
                    entry.getValue() == null ||
                    entry.getValue().length() > 4096
                ) {
                    throw new ValidationException(
                        "Invalid environment configuration"
                    );
                }
            }

            for (String volume : volumeNames) {
                if (!volumes.containsKey(volume)) {
                    throw new NotFoundException(
                        "Unknown volume: " + volume
                    );
                }
            }

            List<String> violations = deploymentPolicy.evaluate(
                image,
                resources,
                ports,
                security
            );

            if (!violations.isEmpty()) {
                throw new PolicyViolationException(
                    String.join(", ", violations)
                );
            }

            for (PortMapping candidate : ports) {
                for (ContainerRecord existing : containers.values()) {
                    if (
                        existing.state() == ContainerState.REMOVED
                    ) {
                        continue;
                    }

                    boolean conflict = existing.ports().stream().anyMatch(
                        current ->
                            current.hostPort() == candidate.hostPort() &&
                            current.protocol().equals(candidate.protocol())
                    );

                    if (conflict) {
                        throw new GovernanceException(
                            "Host port conflict: " + candidate.hostPort()
                        );
                    }
                }
            }

            ContainerRecord container = new ContainerRecord(
                name,
                image,
                resources,
                ports,
                environment,
                volumeNames,
                restartPolicy
            );

            containers.put(container.id(), container);
            names.put(name, container.id());

            record(
                "CONTAINER_CREATED",
                name,
                image.digest()
            );

            return container;
        }

        ContainerRecord get(String identifier) {
            String id = names.getOrDefault(identifier, identifier);

            ContainerRecord container = containers.get(id);

            if (
                container == null ||
                container.state() == ContainerState.REMOVED
            ) {
                throw new NotFoundException("Container not found");
            }

            return container;
        }

        void addApproval(
            String identifier,
            String reviewer,
            boolean approved,
            String comment
        ) {
            ContainerRecord container = get(identifier);

            container.approvals.add(new Approval(
                reviewer,
                approved,
                Instant.now(),
                comment
            ));

            record(
                "APPROVAL_RECORDED",
                container.name(),
                reviewer
            );
        }

        void addStatusCheck(
            String identifier,
            String name,
            CheckState state
        ) {
            ContainerRecord container = get(identifier);

            container.checks.put(
                name,
                new StatusCheck(name, state)
            );

            record(
                "STATUS_CHECK_RECORDED",
                container.name(),
                name + ":" + state
            );
        }

        EligibilityResult evaluateGovernance(String identifier) {
            ContainerRecord container = get(identifier);

            List<String> violations = new ArrayList<>(
                approvalPolicy.evaluate(container.approvals)
            );

            for (StatusCheck check : container.checks.values()) {
                if (check.state() != CheckState.PASSED) {
                    violations.add(
                        "STATUS_CHECK_NOT_PASSED:" + check.name()
                    );
                }
            }

            return new EligibilityResult(
                violations.isEmpty(),
                violations
            );
        }

        void start(String identifier) {
            ContainerRecord container = get(identifier);

            if (!Set.of(
                ContainerState.CREATED,
                ContainerState.STOPPED,
                ContainerState.FAILED
            ).contains(container.state)) {
                throw new StateTransitionException(
                    "Invalid container start transition"
                );
            }

            ResourceLimits resources = container.resources;

            if (usedCPU + resources.cpuCores() > totalCPU + 1e-9) {
                throw new ResourceException("Insufficient CPU capacity");
            }

            if (
                usedMemoryMB + resources.memoryMB() >
                totalMemoryMB
            ) {
                throw new ResourceException("Insufficient memory capacity");
            }

            usedCPU += resources.cpuCores();
            usedMemoryMB += resources.memoryMB();

            container.state = ContainerState.RUNNING;
            container.health = "healthy";
            container.exitCode = 0;

            record("CONTAINER_STARTED", container.name(), "Running");
        }

        void pause(String identifier) {
            ContainerRecord container = get(identifier);

            if (container.state != ContainerState.RUNNING) {
                throw new StateTransitionException(
                    "Only running containers can be paused"
                );
            }

            container.state = ContainerState.PAUSED;

            record("CONTAINER_PAUSED", container.name(), "Paused");
        }

        void resume(String identifier) {
            ContainerRecord container = get(identifier);

            if (container.state != ContainerState.PAUSED) {
                throw new StateTransitionException(
                    "Container is not paused"
                );
            }

            container.state = ContainerState.RUNNING;

            record("CONTAINER_RESUMED", container.name(), "Running");
        }

        void stop(String identifier, int exitCode) {
            ContainerRecord container = get(identifier);

            if (!Set.of(
                ContainerState.RUNNING,
                ContainerState.PAUSED
            ).contains(container.state)) {
                throw new StateTransitionException(
                    "Container is not active"
                );
            }

            if (exitCode < 0 || exitCode > 255) {
                throw new ValidationException("Invalid exit code");
            }

            usedCPU -= container.resources.cpuCores();
            usedMemoryMB -= container.resources.memoryMB();

            if (Math.abs(usedCPU) < 1e-9) {
                usedCPU = 0;
            }

            if (usedMemoryMB < 0) {
                throw new IllegalStateException(
                    "Resource accounting corruption"
                );
            }

            container.exitCode = exitCode;
            container.state = exitCode == 0
                ? ContainerState.STOPPED
                : ContainerState.FAILED;

            container.health = "stopped";

            record(
                "CONTAINER_STOPPED",
                container.name(),
                "Exit code: " + exitCode
            );
        }

        void simulateFailure(String identifier, int exitCode) {
            ContainerRecord container = get(identifier);

            RestartPolicy policy = container.restartPolicy;

            stop(identifier, exitCode);

            boolean restart =
                policy == RestartPolicy.ALWAYS ||
                (
                    policy == RestartPolicy.ON_FAILURE &&
                    exitCode != 0
                ) ||
                (
                    policy == RestartPolicy.UNLESS_STOPPED &&
                    exitCode != 0
                );

            if (restart) {
                container.restartCount++;
                start(identifier);
            }
        }

        void updateHealth(String identifier, boolean healthy) {
            ContainerRecord container = get(identifier);

            if (container.state != ContainerState.RUNNING) {
                throw new StateTransitionException(
                    "Health checks require running state"
                );
            }

            container.health = healthy ? "healthy" : "unhealthy";

            record(
                "HEALTH_UPDATED",
                container.name(),
                container.health
            );
        }

        void connectNetwork(String identifier, String networkName) {
            ContainerRecord container = get(identifier);

            Set<String> members = networks.get(networkName);

            if (members == null) {
                throw new NotFoundException("Network not found");
            }

            members.add(container.id());

            record(
                "NETWORK_CONNECTED",
                container.name(),
                networkName
            );
        }

        void remove(String identifier) {
            ContainerRecord container = get(identifier);

            if (Set.of(
                ContainerState.RUNNING,
                ContainerState.PAUSED
            ).contains(container.state)) {
                usedCPU -= container.resources.cpuCores();
                usedMemoryMB -= container.resources.memoryMB();
            }

            container.state = ContainerState.REMOVED;
            container.health = "removed";

            names.remove(container.name());

            networks.values().forEach(
                members -> members.remove(container.id())
            );

            record("CONTAINER_REMOVED", container.name(), "Removed");
        }

        GovernanceReport report() {
            int active = (int) containers.values().stream()
                .filter(c -> c.state() != ContainerState.REMOVED)
                .count();

            int running = (int) containers.values().stream()
                .filter(c -> c.state() == ContainerState.RUNNING)
                .count();

            return new GovernanceReport(
                active,
                running,
                usedCPU,
                totalCPU,
                usedMemoryMB,
                totalMemoryMB,
                registry.list().size(),
                volumes.size(),
                networks.size()
            );
        }

        List<AuditEvent> auditHistory() {
            return Collections.unmodifiableList(audit);
        }
    }

    public static void main(String[] args) {

        try {
            ImageRegistry registry = new ImageRegistry();

            ContainerImage image = new ContainerImage(
                "enterprise/api",
                "1.0.0",
                "sha256:enterprise-api-001",
                "amd64",
                Severity.LOW,
                0,
                List.of(
                    new ImageLayer("base-runtime", "sha256:layer1", 102400),
                    new ImageLayer("dependencies", "sha256:layer2", 204800),
                    new ImageLayer("application", "sha256:layer3", 51200)
                ),
                Instant.now()
            );

            registry.register(image);

            DeploymentPolicy deploymentPolicy = new DeploymentPolicy(
                0,
                Severity.LOW,
                Set.of("amd64", "arm64"),
                Set.of(8080, 8443),
                true,
                true,
                true,
                true,
                128
            );

            ApprovalPolicy approvalPolicy = new ApprovalPolicy(
                2,
                Set.of(
                    "security-reviewer",
                    "platform-reviewer",
                    "operations-reviewer"
                )
            );

            ContainerService service = new ContainerService(
                registry,
                deploymentPolicy,
                approvalPolicy,
                8,
                16384
            );

            service.createVolume("api-storage");
            service.createNetwork("internal-network");

            service.writeVolume(
                "api-storage",
                "/data/config.json",
                "{\"environment\":\"production\"}"
            );

            ContainerRecord container = service.create(
                "api-production",
                image.reference(),
                new ResourceLimits(2.0, 1024),
                List.of(new PortMapping(8080, 8000, "tcp")),
                Map.of(
                    "APP_ENV", "production",
                    "LOG_LEVEL", "INFO"
                ),
                List.of("api-storage"),
                RestartPolicy.ON_FAILURE,
                new SecurityConfiguration(
                    false,
                    false,
                    true,
                    true
                )
            );

            service.addApproval(
                container.id(),
                "security-reviewer",
                true,
                "Security policy accepted"
            );

            service.addApproval(
                container.id(),
                "platform-reviewer",
                true,
                "Deployment configuration accepted"
            );

            service.addStatusCheck(
                container.id(),
                "image-scan",
                CheckState.PASSED
            );

            service.addStatusCheck(
                container.id(),
                "configuration-validation",
                CheckState.PASSED
            );

            EligibilityResult eligibility =
                service.evaluateGovernance(container.id());

            System.out.println("Governance eligibility: " + eligibility);

            if (!eligibility.eligible()) {
                throw new PolicyViolationException(
                    String.join(", ", eligibility.violations())
                );
            }

            service.start(container.id());
            service.connectNetwork(container.id(), "internal-network");
            service.updateHealth(container.id(), true);

            service.pause(container.id());
            service.resume(container.id());

            service.simulateFailure(container.id(), 1);

            System.out.println("\nContainer state:");
            System.out.println(container.state());
            System.out.println("Health: " + container.health());
            System.out.println("Restarts: " + container.restartCount());

            System.out.println("\nRuntime report:");
            System.out.println(service.report());

            service.stop(container.id(), 0);
            service.remove(container.id());

            if (
                service.report().usedCPU() != 0 ||
                service.report().usedMemoryMB() != 0
            ) {
                throw new IllegalStateException(
                    "Resource accounting failure"
                );
            }

            if (!service.readVolume(
                "api-storage",
                "/data/config.json"
            ).equals("{\"environment\":\"production\"}")) {
                throw new IllegalStateException(
                    "Persistent volume verification failed"
                );
            }

            // Reject deployments that violate security requirements.
            boolean privilegedRejected = false;

            try {
                service.create(
                    "unsafe-container",
                    image.reference(),
                    new ResourceLimits(1, 512),
                    List.of(),
                    Map.of(),
                    List.of(),
                    RestartPolicy.NO,
                    new SecurityConfiguration(
                        true,
                        true,
                        false,
                        false
                    )
                );
            } catch (PolicyViolationException exception) {
                privilegedRejected = true;
                System.out.println(
                    "\nSecurity rejection: " + exception.getMessage()
                );
            }

            if (!privilegedRejected) {
                throw new IllegalStateException(
                    "Security policy failed"
                );
            }

            System.out.println("\nAudit events: " +
                service.auditHistory().size());

            System.out.println("All enterprise governance assertions passed.");

        } catch (GovernanceException exception) {
            System.err.println(
                "GOVERNANCE ERROR: " + exception.getMessage()
            );
            System.exit(1);
        }
    }
}
