import java.util.*;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/**
 * Infrastructure as Code: Enterprise Declarative Infrastructure.
 *
 * Java 17 implementation featuring:
 * - Strongly typed infrastructure resources
 * - Immutable domain records
 * - Dependency management
 * - Declarative planning
 * - Infrastructure policy objects
 * - Lifecycle state transitions
 * - Provider abstraction
 * - Drift detection
 * - Approval-based production deployment
 * - Idempotent execution
 * - Structured validation and exceptions
 */

public class InfrastructureGovernance {

    enum ResourceType {
        NETWORK,
        SECURITY_GROUP,
        COMPUTE,
        DATABASE,
        STORAGE
    }

    enum Action {
        CREATE,
        UPDATE,
        REPLACE,
        DELETE,
        NO_OP
    }

    enum DeploymentStatus {
        PLANNED,
        APPROVED,
        APPLYING,
        APPLIED,
        FAILED
    }

    record Resource(
        String name,
        ResourceType type,
        Map<String, String> properties,
        List<String> dependencies,
        Set<String> immutableProperties
    ) {
        Resource {
            Objects.requireNonNull(name);
            Objects.requireNonNull(type);
            Objects.requireNonNull(properties);
            Objects.requireNonNull(dependencies);
            Objects.requireNonNull(immutableProperties);

            if (!name.matches("[a-zA-Z][a-zA-Z0-9_-]{0,62}")) {
                throw new IllegalArgumentException(
                    "Invalid resource name: " + name
                );
            }

            properties = Map.copyOf(properties);
            dependencies = List.copyOf(dependencies);
            immutableProperties = Set.copyOf(immutableProperties);

            if (type == ResourceType.COMPUTE &&
                !properties.containsKey("instanceType")) {
                throw new IllegalArgumentException(
                    "Compute instance type is required"
                );
            }

            if (properties.containsKey("password") ||
                properties.containsKey("secretKey")) {
                throw new IllegalArgumentException(
                    "Secrets must be managed outside infrastructure state"
                );
            }
        }
    }

    record StateEntry(
        String resourceId,
        Map<String, String> properties
    ) {
        StateEntry {
            Objects.requireNonNull(resourceId);
            properties = Map.copyOf(properties);
        }
    }

    record PlannedChange(
        String resourceName,
        Action action,
        Map<String, String> desiredProperties,
        String reason
    ) {}

    record PolicyViolation(
        String resourceName,
        String message
    ) {}

    static class InfrastructureException extends RuntimeException {
        InfrastructureException(String message) {
            super(message);
        }
    }

    static class DeploymentException extends RuntimeException {
        DeploymentException(String message) {
            super(message);
        }
    }

    interface InfrastructureProvider {
        StateEntry create(Resource resource);

        StateEntry update(
            String name,
            Map<String, String> properties
        );

        void delete(String name);

        Optional<StateEntry> inspect(String name);
    }

    static final class LocalProvider implements InfrastructureProvider {

        private final Map<String, StateEntry> resources =
            new HashMap<>();

        private final AtomicLong sequence = new AtomicLong(1);

        @Override
        public synchronized StateEntry create(Resource resource) {
            if (resources.containsKey(resource.name())) {
                throw new InfrastructureException(
                    "Resource already exists: " + resource.name()
                );
            }

            StateEntry entry = new StateEntry(
                "infra-" + sequence.getAndIncrement(),
                resource.properties()
            );

            resources.put(resource.name(), entry);

            return entry;
        }

        @Override
        public synchronized StateEntry update(
            String name,
            Map<String, String> properties
        ) {
            if (!resources.containsKey(name)) {
                throw new InfrastructureException(
                    "Cannot update missing resource: " + name
                );
            }

            StateEntry previous = resources.get(name);

            StateEntry updated = new StateEntry(
                previous.resourceId(),
                properties
            );

            resources.put(name, updated);

            return updated;
        }

        @Override
        public synchronized void delete(String name) {
            if (resources.remove(name) == null) {
                throw new InfrastructureException(
                    "Cannot delete missing resource: " + name
                );
            }
        }

        @Override
        public synchronized Optional<StateEntry> inspect(String name) {
            return Optional.ofNullable(resources.get(name));
        }

        public synchronized void injectDrift(
            String name,
            String property,
            String value
        ) {
            StateEntry entry = resources.get(name);

            if (entry == null) {
                throw new InfrastructureException(
                    "Unknown resource: " + name
                );
            }

            Map<String, String> modified =
                new HashMap<>(entry.properties());

            modified.put(property, value);

            resources.put(
                name,
                new StateEntry(entry.resourceId(), modified)
            );
        }
    }

    static final class Configuration {

        private final Map<String, Resource> resources;

        Configuration(List<Resource> input) {
            Map<String, Resource> indexed = new LinkedHashMap<>();

            for (Resource resource : input) {
                if (indexed.putIfAbsent(
                    resource.name(),
                    resource
                ) != null) {
                    throw new InfrastructureException(
                        "Duplicate resource: " + resource.name()
                    );
                }
            }

            resources = Collections.unmodifiableMap(indexed);

            deploymentOrder();
        }

        Map<String, Resource> resources() {
            return resources;
        }

        List<String> deploymentOrder() {
            Set<String> completed = new HashSet<>();
            Set<String> active = new HashSet<>();
            List<String> result = new ArrayList<>();

            for (String name : resources.keySet()) {
                visit(name, completed, active, result);
            }

            return List.copyOf(result);
        }

        private void visit(
            String name,
            Set<String> completed,
            Set<String> active,
            List<String> result
        ) {
            if (completed.contains(name)) {
                return;
            }

            if (!active.add(name)) {
                throw new InfrastructureException(
                    "Dependency cycle detected: " + name
                );
            }

            Resource resource = resources.get(name);

            if (resource == null) {
                throw new InfrastructureException(
                    "Unknown dependency: " + name
                );
            }

            for (String dependency : resource.dependencies()) {
                if (!resources.containsKey(dependency)) {
                    throw new InfrastructureException(
                        "Missing dependency: " + dependency
                    );
                }

                visit(dependency, completed, active, result);
            }

            active.remove(name);
            completed.add(name);
            result.add(name);
        }
    }

    interface GovernanceRule {
        List<PolicyViolation> evaluate(Configuration configuration);
    }

    static final class SecurityPolicy implements GovernanceRule {

        private final Set<String> permittedRegions;
        private final int maximumComputeResources;

        SecurityPolicy(
            Set<String> permittedRegions,
            int maximumComputeResources
        ) {
            if (maximumComputeResources < 1) {
                throw new IllegalArgumentException(
                    "Compute limit must be positive"
                );
            }

            this.permittedRegions = Set.copyOf(permittedRegions);
            this.maximumComputeResources = maximumComputeResources;
        }

        @Override
        public List<PolicyViolation> evaluate(
            Configuration configuration
        ) {
            List<PolicyViolation> violations = new ArrayList<>();

            long computeCount = configuration.resources()
                .values()
                .stream()
                .filter(r -> r.type() == ResourceType.COMPUTE)
                .count();

            if (computeCount > maximumComputeResources) {
                violations.add(new PolicyViolation(
                    "configuration",
                    "Maximum compute resource count exceeded"
                ));
            }

            for (Resource resource :
                 configuration.resources().values()) {

                Map<String, String> properties =
                    resource.properties();

                if (resource.type() == ResourceType.COMPUTE) {
                    String region = properties.get("region");

                    if (!permittedRegions.contains(region)) {
                        violations.add(new PolicyViolation(
                            resource.name(),
                            "Compute region is not permitted"
                        ));
                    }
                }

                if (resource.type() == ResourceType.DATABASE ||
                    resource.type() == ResourceType.STORAGE) {

                    if (!"true".equals(properties.get("encryption"))) {
                        violations.add(new PolicyViolation(
                            resource.name(),
                            "Encryption is mandatory"
                        ));
                    }
                }

                if (resource.type() == ResourceType.STORAGE &&
                    "true".equals(properties.get("publicAccess"))) {

                    violations.add(new PolicyViolation(
                        resource.name(),
                        "Public storage access is prohibited"
                    ));
                }
            }

            return List.copyOf(violations);
        }
    }

    static final class Deployment {

        private final Configuration configuration;
        private final InfrastructureProvider provider;
        private final List<GovernanceRule> rules;

        private final Map<String, StateEntry> state =
            new LinkedHashMap<>();

        private DeploymentStatus status = DeploymentStatus.PLANNED;

        private boolean productionApproved;

        Deployment(
            Configuration configuration,
            InfrastructureProvider provider,
            List<GovernanceRule> rules
        ) {
            this.configuration = configuration;
            this.provider = provider;
            this.rules = List.copyOf(rules);
        }

        synchronized void approveProduction(String approver) {
            if (approver == null || approver.isBlank()) {
                throw new IllegalArgumentException(
                    "A valid approver identity is required"
                );
            }

            if (status != DeploymentStatus.PLANNED) {
                throw new DeploymentException(
                    "Deployment is not awaiting approval"
                );
            }

            productionApproved = true;
            status = DeploymentStatus.APPROVED;

            System.out.println(
                "Production deployment approved by " + approver
            );
        }

        List<PolicyViolation> evaluatePolicies() {
            return rules.stream()
                .flatMap(rule ->
                    rule.evaluate(configuration).stream()
                )
                .collect(Collectors.toUnmodifiableList());
        }

        synchronized List<PlannedChange> plan() {
            List<PlannedChange> changes = new ArrayList<>();

            for (String name : configuration.deploymentOrder()) {
                Resource resource =
                    configuration.resources().get(name);

                StateEntry current = state.get(name);

                if (current == null) {
                    changes.add(new PlannedChange(
                        name,
                        Action.CREATE,
                        resource.properties(),
                        "Resource absent from state"
                    ));

                    continue;
                }

                if (current.properties().equals(resource.properties())) {
                    changes.add(new PlannedChange(
                        name,
                        Action.NO_OP,
                        resource.properties(),
                        "Desired state matches recorded state"
                    ));

                    continue;
                }

                boolean immutableChanged =
                    resource.immutableProperties()
                        .stream()
                        .anyMatch(key ->
                            !Objects.equals(
                                current.properties().get(key),
                                resource.properties().get(key)
                            )
                        );

                changes.add(new PlannedChange(
                    name,
                    immutableChanged
                        ? Action.REPLACE
                        : Action.UPDATE,
                    resource.properties(),
                    immutableChanged
                        ? "Immutable property changed"
                        : "Mutable property changed"
                ));
            }

            for (String name : state.keySet()) {
                if (!configuration.resources().containsKey(name)) {
                    changes.add(new PlannedChange(
                        name,
                        Action.DELETE,
                        Map.of(),
                        "Resource removed from configuration"
                    ));
                }
            }

            return List.copyOf(changes);
        }

        synchronized void apply(boolean production) {
            if (status == DeploymentStatus.APPLYING) {
                throw new DeploymentException(
                    "Deployment is already running"
                );
            }

            if (production && !productionApproved) {
                throw new DeploymentException(
                    "Production approval is required"
                );
            }

            List<PolicyViolation> violations = evaluatePolicies();

            if (!violations.isEmpty()) {
                throw new DeploymentException(
                    "Policy evaluation failed: " + violations
                );
            }

            List<PlannedChange> changes = plan();

            status = DeploymentStatus.APPLYING;

            try {
                for (PlannedChange change : changes) {
                    String name = change.resourceName();

                    switch (change.action()) {
                        case CREATE -> {
                            Resource resource =
                                configuration.resources().get(name);

                            state.put(
                                name,
                                provider.create(resource)
                            );
                        }

                        case UPDATE -> state.put(
                            name,
                            provider.update(
                                name,
                                change.desiredProperties()
                            )
                        );

                        case REPLACE -> {
                            provider.delete(name);

                            Resource resource =
                                configuration.resources().get(name);

                            state.put(
                                name,
                                provider.create(resource)
                            );
                        }

                        case DELETE -> {
                            provider.delete(name);
                            state.remove(name);
                        }

                        case NO_OP -> {
                            // No provider operation is necessary.
                        }
                    }

                    System.out.println(
                        change.action() + ": " + name
                    );
                }

                status = DeploymentStatus.APPLIED;

            } catch (RuntimeException exception) {
                status = DeploymentStatus.FAILED;

                throw new DeploymentException(
                    "Deployment failed: " + exception.getMessage()
                );
            }
        }

        List<String> detectDrift() {
            List<String> differences = new ArrayList<>();

            for (Map.Entry<String, StateEntry> entry :
                 state.entrySet()) {

                Optional<StateEntry> actual =
                    provider.inspect(entry.getKey());

                if (actual.isEmpty()) {
                    differences.add(
                        entry.getKey() + ": missing resource"
                    );

                } else if (!actual.get().properties().equals(
                    entry.getValue().properties()
                )) {
                    differences.add(
                        entry.getKey() + ": property drift"
                    );
                }
            }

            return List.copyOf(differences);
        }

        DeploymentStatus status() {
            return status;
        }

        int resourceCount() {
            return state.size();
        }
    }

    static Configuration createProductionConfiguration() {
        return new Configuration(List.of(
            new Resource(
                "network",
                ResourceType.NETWORK,
                Map.of(
                    "cidr", "10.0.0.0/16",
                    "region", "ap-south-1"
                ),
                List.of(),
                Set.of("cidr")
            ),

            new Resource(
                "security",
                ResourceType.SECURITY_GROUP,
                Map.of(
                    "httpsPort", "443",
                    "restrictedSsh", "true"
                ),
                List.of("network"),
                Set.of()
            ),

            new Resource(
                "application",
                ResourceType.COMPUTE,
                Map.of(
                    "instanceType", "t3.medium",
                    "region", "ap-south-1",
                    "monitoring", "true"
                ),
                List.of("network", "security"),
                Set.of("instanceType")
            ),

            new Resource(
                "database",
                ResourceType.DATABASE,
                Map.of(
                    "engine", "postgresql",
                    "encryption", "true",
                    "storageGB", "100"
                ),
                List.of("network"),
                Set.of()
            ),

            new Resource(
                "backup",
                ResourceType.STORAGE,
                Map.of(
                    "encryption", "true",
                    "publicAccess", "false",
                    "versioning", "true"
                ),
                List.of(),
                Set.of()
            )
        ));
    }

    static void runTests() {
        Configuration configuration =
            createProductionConfiguration();

        LocalProvider provider = new LocalProvider();

        SecurityPolicy securityPolicy = new SecurityPolicy(
            Set.of("ap-south-1", "ap-southeast-1"),
            10
        );

        Deployment deployment = new Deployment(
            configuration,
            provider,
            List.of(securityPolicy)
        );

        if (deployment.plan().size() != 5) {
            throw new AssertionError("Initial plan is incorrect");
        }

        deployment.apply(false);

        if (deployment.resourceCount() != 5) {
            throw new AssertionError("Initial deployment failed");
        }

        if (deployment.plan().stream().anyMatch(
            change -> change.action() != Action.NO_OP
        )) {
            throw new AssertionError("Idempotency failed");
        }

        provider.injectDrift(
            "application",
            "monitoring",
            "false"
        );

        if (deployment.detectDrift().isEmpty()) {
            throw new AssertionError("Drift detection failed");
        }

        deployment.apply(false);

        if (!deployment.detectDrift().isEmpty()) {
            throw new AssertionError("Drift correction failed");
        }

        boolean productionApprovalRequired = false;

        try {
            deployment.apply(true);
        } catch (DeploymentException exception) {
            productionApprovalRequired = true;
        }

        if (!productionApprovalRequired) {
            throw new AssertionError(
                "Production approval was not enforced"
            );
        }

        deployment.approveProduction("infrastructure-admin");
        deployment.apply(true);

        System.out.println("All Java 17 tests passed.");
    }

    public static void main(String[] args) {
        try {
            if (args.length > 0 && args[0].equals("--test")) {
                runTests();
                return;
            }

            Configuration configuration =
                createProductionConfiguration();

            LocalProvider provider = new LocalProvider();

            SecurityPolicy policy = new SecurityPolicy(
                Set.of("ap-south-1", "ap-southeast-1"),
                10
            );

            Deployment deployment = new Deployment(
                configuration,
                provider,
                List.of(policy)
            );

            System.out.println("INFRASTRUCTURE PLAN");

            deployment.plan().forEach(change ->
                System.out.println(
                    change.action() + " " +
                    change.resourceName() + " | " +
                    change.reason()
                )
            );

            System.out.println("\nPOLICY EVALUATION");

            List<PolicyViolation> violations =
                deployment.evaluatePolicies();

            if (!violations.isEmpty()) {
                violations.forEach(System.err::println);
                throw new DeploymentException(
                    "Infrastructure policy failed"
                );
            }

            System.out.println("All policies passed.");

            deployment.apply(false);

            System.out.println("\nDRIFT DETECTION");

            List<String> drift = deployment.detectDrift();

            if (drift.isEmpty()) {
                System.out.println("No drift detected.");
            } else {
                drift.forEach(System.out::println);
            }

            System.out.println(
                "\nDeployment status: " + deployment.status()
            );

            System.out.println(
                "Managed resources: " + deployment.resourceCount()
            );

        } catch (RuntimeException exception) {
            System.err.println(
                "Infrastructure failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
