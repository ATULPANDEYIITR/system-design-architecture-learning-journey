import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.stream.Collectors;

/*
 * Cloud Computing Fundamentals
 * Enterprise IaaS, PaaS and SaaS Governance
 *
 * Java 17 implementation.
 *
 * Features:
 * - Enterprise cloud resource management
 * - Explicit service models
 * - Immutable configuration records
 * - Resource lifecycle management
 * - Cost management
 * - Security policy evaluation
 * - Shared responsibility
 * - Capacity governance
 * - Audit events
 * - Exception handling
 */

public class CloudGovernance {

    enum ServiceModel {
        IAAS,
        PAAS,
        SAAS
    }

    enum ResourceState {
        REQUESTED,
        RUNNING,
        STOPPED,
        FAILED,
        TERMINATED
    }

    enum Responsibility {
        PROVIDER,
        CUSTOMER,
        SHARED
    }

    enum Environment {
        DEVELOPMENT,
        TESTING,
        PRODUCTION
    }

    static class CloudException extends RuntimeException {
        CloudException(String message) {
            super(message);
        }
    }

    static class PolicyViolationException extends CloudException {
        PolicyViolationException(String message) {
            super(message);
        }
    }

    record Region(String code, String availabilityZone) {
        Region {
            Objects.requireNonNull(code);
            Objects.requireNonNull(availabilityZone);

            if (!code.matches("[a-z]{2,4}-[a-z]+-\\d+")) {
                throw new CloudException("Invalid region code.");
            }

            if (!availabilityZone.startsWith(code)) {
                throw new CloudException(
                    "Availability zone does not belong to region."
                );
            }
        }
    }

    record Pricing(
        double cpuHourly,
        double memoryHourly,
        double storageMonthly
    ) {
        Pricing {
            validateRate(cpuHourly);
            validateRate(memoryHourly);
            validateRate(storageMonthly);
        }

        private static void validateRate(double value) {
            if (!Double.isFinite(value) || value < 0) {
                throw new CloudException("Invalid pricing rate.");
            }
        }
    }

    record ResourceSpec(
        String name,
        ServiceModel model,
        int cpu,
        int memoryGB,
        int storageGB,
        int monthlyHours,
        Pricing pricing,
        Environment environment,
        boolean encryptionEnabled,
        boolean mfaEnabled,
        boolean backupEnabled,
        boolean publicAccess
    ) {
        ResourceSpec {
            Objects.requireNonNull(name);
            Objects.requireNonNull(model);
            Objects.requireNonNull(pricing);
            Objects.requireNonNull(environment);

            if (name.isBlank() || name.length() > 100) {
                throw new CloudException("Invalid resource name.");
            }

            if (cpu < 1 || cpu > 256) {
                throw new CloudException("Invalid CPU allocation.");
            }

            if (memoryGB < 1 || memoryGB > 4096) {
                throw new CloudException("Invalid memory allocation.");
            }

            if (storageGB < 1 || storageGB > 100000) {
                throw new CloudException("Invalid storage allocation.");
            }

            if (monthlyHours < 0 || monthlyHours > 744) {
                throw new CloudException("Invalid operating hours.");
            }
        }
    }

    record CostBreakdown(
        double compute,
        double memory,
        double storage,
        double total
    ) {}

    record SecurityFinding(
        String control,
        String description
    ) {}

    record SecurityAssessment(
        boolean compliant,
        List<SecurityFinding> findings
    ) {
        SecurityAssessment {
            findings = List.copyOf(findings);
        }
    }

    record AuditEvent(
        Instant timestamp,
        String resourceId,
        String action,
        String actor
    ) {}

    record Capacity(
        int maximumCPU,
        int maximumMemoryGB,
        double monthlyBudget
    ) {
        Capacity {
            if (
                maximumCPU < 1 ||
                maximumMemoryGB < 1 ||
                !Double.isFinite(monthlyBudget) ||
                monthlyBudget < 0
            ) {
                throw new CloudException("Invalid capacity policy.");
            }
        }
    }

    interface CostPolicy {
        CostBreakdown calculate(ResourceSpec specification);
    }

    static final class StandardCostPolicy implements CostPolicy {

        @Override
        public CostBreakdown calculate(ResourceSpec spec) {
            double compute =
                spec.cpu() *
                spec.pricing().cpuHourly() *
                spec.monthlyHours();

            double memory =
                spec.memoryGB() *
                spec.pricing().memoryHourly() *
                spec.monthlyHours();

            double storage =
                spec.storageGB() *
                spec.pricing().storageMonthly();

            return new CostBreakdown(
                compute,
                memory,
                storage,
                compute + memory + storage
            );
        }
    }

    static final class ResponsibilityPolicy {

        private final Map<ServiceModel, Map<String, Responsibility>> policies =
            new EnumMap<>(ServiceModel.class);

        ResponsibilityPolicy() {
            policies.put(
                ServiceModel.IAAS,
                createPolicy(
                    Responsibility.PROVIDER,
                    Responsibility.CUSTOMER,
                    Responsibility.CUSTOMER,
                    Responsibility.CUSTOMER
                )
            );

            policies.put(
                ServiceModel.PAAS,
                createPolicy(
                    Responsibility.PROVIDER,
                    Responsibility.PROVIDER,
                    Responsibility.CUSTOMER,
                    Responsibility.SHARED
                )
            );

            policies.put(
                ServiceModel.SAAS,
                createPolicy(
                    Responsibility.PROVIDER,
                    Responsibility.PROVIDER,
                    Responsibility.PROVIDER,
                    Responsibility.SHARED
                )
            );
        }

        private Map<String, Responsibility> createPolicy(
            Responsibility infrastructure,
            Responsibility operatingSystem,
            Responsibility application,
            Responsibility identity
        ) {
            Map<String, Responsibility> map = new HashMap<>();

            map.put("physical_infrastructure", infrastructure);
            map.put("operating_system", operatingSystem);
            map.put("application", application);
            map.put("identity_configuration", identity);

            return Collections.unmodifiableMap(map);
        }

        Map<String, Responsibility> get(ServiceModel model) {
            return policies.get(model);
        }
    }

    static final class SecurityPolicy {

        SecurityAssessment evaluate(ResourceSpec spec) {
            List<SecurityFinding> findings = new ArrayList<>();

            if (!spec.encryptionEnabled()) {
                findings.add(new SecurityFinding(
                    "ENCRYPTION",
                    "Storage encryption is disabled."
                ));
            }

            if (!spec.mfaEnabled()) {
                findings.add(new SecurityFinding(
                    "MFA",
                    "Multi-factor authentication is disabled."
                ));
            }

            if (
                spec.environment() == Environment.PRODUCTION &&
                !spec.backupEnabled()
            ) {
                findings.add(new SecurityFinding(
                    "BACKUP",
                    "Production backup is not enabled."
                ));
            }

            if (spec.publicAccess()) {
                findings.add(new SecurityFinding(
                    "NETWORK",
                    "Public access requires explicit approval."
                ));
            }

            return new SecurityAssessment(
                findings.isEmpty(),
                findings
            );
        }
    }

    static final class CloudResource {

        private final String id;
        private final ResourceSpec specification;
        private ResourceState state;

        CloudResource(ResourceSpec specification) {
            this.id = UUID.randomUUID().toString();
            this.specification = specification;
            this.state = ResourceState.REQUESTED;
        }

        String id() {
            return id;
        }

        ResourceSpec specification() {
            return specification;
        }

        ResourceState state() {
            return state;
        }

        void transition(ResourceState next) {
            boolean allowed = switch (state) {
                case REQUESTED ->
                    next == ResourceState.RUNNING ||
                    next == ResourceState.FAILED;

                case RUNNING ->
                    next == ResourceState.STOPPED ||
                    next == ResourceState.TERMINATED ||
                    next == ResourceState.FAILED;

                case STOPPED ->
                    next == ResourceState.RUNNING ||
                    next == ResourceState.TERMINATED ||
                    next == ResourceState.FAILED;

                case FAILED ->
                    next == ResourceState.TERMINATED;

                case TERMINATED -> false;
            };

            if (!allowed) {
                throw new CloudException(
                    "Invalid transition: " + state + " -> " + next
                );
            }

            state = next;
        }
    }

    static final class CloudRepository {

        private final Map<String, CloudResource> resources =
            new HashMap<>();

        void save(CloudResource resource) {
            if (resources.putIfAbsent(resource.id(), resource) != null) {
                throw new CloudException("Duplicate resource.");
            }
        }

        CloudResource find(String id) {
            CloudResource resource = resources.get(id);

            if (resource == null) {
                throw new CloudException("Resource not found.");
            }

            return resource;
        }

        List<CloudResource> findAll() {
            return List.copyOf(resources.values());
        }
    }

    static final class CloudGovernanceService {

        private final CloudRepository repository;
        private final CostPolicy costPolicy;
        private final SecurityPolicy securityPolicy;
        private final ResponsibilityPolicy responsibilityPolicy;
        private final Capacity capacity;
        private final List<AuditEvent> auditLog = new ArrayList<>();

        CloudGovernanceService(
            CloudRepository repository,
            CostPolicy costPolicy,
            SecurityPolicy securityPolicy,
            ResponsibilityPolicy responsibilityPolicy,
            Capacity capacity
        ) {
            this.repository = repository;
            this.costPolicy = costPolicy;
            this.securityPolicy = securityPolicy;
            this.responsibilityPolicy = responsibilityPolicy;
            this.capacity = capacity;
        }

        private void record(
            CloudResource resource,
            String action,
            String actor
        ) {
            auditLog.add(new AuditEvent(
                Instant.now(),
                resource.id(),
                action,
                actor
            ));
        }

        double projectedCost() {
            return repository.findAll().stream()
                .filter(resource ->
                    resource.state() != ResourceState.TERMINATED &&
                    resource.state() != ResourceState.FAILED
                )
                .mapToDouble(resource ->
                    costPolicy.calculate(
                        resource.specification()
                    ).total()
                )
                .sum();
        }

        int allocatedCPU() {
            return repository.findAll().stream()
                .filter(resource ->
                    resource.state() == ResourceState.RUNNING ||
                    resource.state() == ResourceState.STOPPED
                )
                .mapToInt(resource ->
                    resource.specification().cpu()
                )
                .sum();
        }

        int allocatedMemory() {
            return repository.findAll().stream()
                .filter(resource ->
                    resource.state() == ResourceState.RUNNING ||
                    resource.state() == ResourceState.STOPPED
                )
                .mapToInt(resource ->
                    resource.specification().memoryGB()
                )
                .sum();
        }

        void provision(ResourceSpec specification, String actor) {
            CostBreakdown cost = costPolicy.calculate(specification);

            if (
                projectedCost() + cost.total() >
                capacity.monthlyBudget()
            ) {
                throw new PolicyViolationException(
                    "Monthly budget limit exceeded."
                );
            }

            if (
                allocatedCPU() + specification.cpu() >
                capacity.maximumCPU()
            ) {
                throw new PolicyViolationException(
                    "CPU capacity exceeded."
                );
            }

            if (
                allocatedMemory() + specification.memoryGB() >
                capacity.maximumMemoryGB()
            ) {
                throw new PolicyViolationException(
                    "Memory capacity exceeded."
                );
            }

            SecurityAssessment assessment =
                securityPolicy.evaluate(specification);

            if (!assessment.compliant()) {
                String findings = assessment.findings().stream()
                    .map(SecurityFinding::description)
                    .collect(Collectors.joining("; "));

                throw new PolicyViolationException(
                    "Security policy rejected provisioning: " + findings
                );
            }

            CloudResource resource = new CloudResource(specification);

            resource.transition(ResourceState.RUNNING);

            repository.save(resource);

            record(resource, "PROVISIONED", actor);
        }

        void stop(String id, String actor) {
            CloudResource resource = repository.find(id);

            resource.transition(ResourceState.STOPPED);

            record(resource, "STOPPED", actor);
        }

        void start(String id, String actor) {
            CloudResource resource = repository.find(id);

            if (
                allocatedCPU() + resource.specification().cpu() >
                capacity.maximumCPU()
            ) {
                throw new PolicyViolationException(
                    "Insufficient CPU capacity."
                );
            }

            if (
                allocatedMemory() + resource.specification().memoryGB() >
                capacity.maximumMemoryGB()
            ) {
                throw new PolicyViolationException(
                    "Insufficient memory capacity."
                );
            }

            resource.transition(ResourceState.RUNNING);

            record(resource, "STARTED", actor);
        }

        void terminate(String id, String actor) {
            CloudResource resource = repository.find(id);

            resource.transition(ResourceState.TERMINATED);

            record(resource, "TERMINATED", actor);
        }

        SecurityAssessment assess(String id) {
            return securityPolicy.evaluate(
                repository.find(id).specification()
            );
        }

        Map<String, Responsibility> responsibilities(
            String id
        ) {
            ServiceModel model =
                repository.find(id).specification().model();

            return responsibilityPolicy.get(model);
        }

        List<AuditEvent> auditEvents() {
            return List.copyOf(auditLog);
        }
    }

    private static ResourceSpec createSpec(
        String name,
        ServiceModel model,
        int cpu,
        int memory,
        int storage,
        Environment environment,
        boolean encryption,
        boolean mfa,
        boolean backup
    ) {
        return new ResourceSpec(
            name,
            model,
            cpu,
            memory,
            storage,
            200,
            new Pricing(0.05, 0.006, 0.12),
            environment,
            encryption,
            mfa,
            backup,
            false
        );
    }

    private static void runTests(
        CloudGovernanceService service
    ) {
        ResourceSpec specification = createSpec(
            "Test Server",
            ServiceModel.IAAS,
            2,
            8,
            50,
            Environment.TESTING,
            true,
            true,
            true
        );

        service.provision(specification, "test-user");

        String id = service.repository.findAll()
            .stream()
            .filter(r -> r.specification().name().equals("Test Server"))
            .findFirst()
            .orElseThrow()
            .id();

        service.stop(id, "test-user");
        service.start(id, "test-user");
        service.terminate(id, "test-user");

        if (
            service.repository.find(id).state() !=
            ResourceState.TERMINATED
        ) {
            throw new AssertionError("Lifecycle test failed.");
        }

        boolean rejected = false;

        try {
            new ResourceSpec(
                "",
                ServiceModel.IAAS,
                2,
                8,
                50,
                100,
                new Pricing(0.05, 0.006, 0.12),
                Environment.TESTING,
                true,
                true,
                true,
                false
            );
        } catch (CloudException expected) {
            rejected = true;
        }

        if (!rejected) {
            throw new AssertionError("Validation test failed.");
        }

        System.out.println("All Java tests passed.");
    }

    public static void main(String[] args) {

        try {
            Region region = new Region(
                "ap-south-1",
                "ap-south-1a"
            );

            System.out.println("Cloud region: " + region.code());

            CloudRepository repository = new CloudRepository();

            CloudGovernanceService service =
                new CloudGovernanceService(
                    repository,
                    new StandardCostPolicy(),
                    new SecurityPolicy(),
                    new ResponsibilityPolicy(),
                    new Capacity(128, 512, 10000)
                );

            List<ResourceSpec> specifications = List.of(
                createSpec(
                    "Production Virtual Machine",
                    ServiceModel.IAAS,
                    4, 16, 200,
                    Environment.PRODUCTION,
                    true, true, true
                ),
                createSpec(
                    "Managed Application Runtime",
                    ServiceModel.PAAS,
                    2, 8, 100,
                    Environment.PRODUCTION,
                    true, true, true
                ),
                createSpec(
                    "Business Software Subscription",
                    ServiceModel.SAAS,
                    1, 4, 50,
                    Environment.PRODUCTION,
                    true, true, true
                )
            );

            for (ResourceSpec specification : specifications) {
                service.provision(
                    specification,
                    "cloud-administrator"
                );
            }

            System.out.println("\nENTERPRISE CLOUD INVENTORY");

            for (CloudResource resource : repository.findAll()) {
                ResourceSpec spec = resource.specification();

                CostBreakdown cost =
                    new StandardCostPolicy().calculate(spec);

                System.out.println(
                    "\nResource: " + spec.name() +
                    "\nModel: " + spec.model() +
                    "\nState: " + resource.state() +
                    "\nMonthly cost: $" +
                    String.format("%.2f", cost.total())
                );

                SecurityAssessment assessment =
                    service.assess(resource.id());

                System.out.println(
                    "Security compliant: " + assessment.compliant()
                );

                System.out.println(
                    "Responsibility: " +
                    service.responsibilities(resource.id())
                );
            }

            System.out.println(
                "\nProjected monthly expenditure: $" +
                String.format("%.2f", service.projectedCost())
            );

            System.out.println(
                "Allocated CPU: " + service.allocatedCPU()
            );

            System.out.println(
                "Allocated memory: " + service.allocatedMemory() + " GB"
            );

            System.out.println(
                "\nAUDIT EVENTS: " + service.auditEvents().size()
            );

            runTests(service);

        } catch (CloudException exception) {
            System.err.println(
                "Governance failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
