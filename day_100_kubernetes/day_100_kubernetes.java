import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Predicate;
import java.util.stream.Collectors;

public class KubernetesEnterprise {

    enum PodPhase {
        PENDING,
        RUNNING,
        FAILED,
        SUCCEEDED
    }

    enum DeploymentStrategy {
        ROLLING_UPDATE,
        RECREATE
    }

    enum Condition {
        INITIALIZED,
        SCHEDULED,
        READY
    }

    static class KubernetesException extends RuntimeException {
        KubernetesException(String message) {
            super(message);
        }
    }

    static class ValidationException extends KubernetesException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class CapacityException extends KubernetesException {
        CapacityException(String message) {
            super(message);
        }
    }

    static class ResourceNotFoundException extends KubernetesException {
        ResourceNotFoundException(String message) {
            super(message);
        }
    }

    static class ResourceRequest {
        final double cpu;
        final int memory;

        ResourceRequest(double cpu, int memory) {
            if (!Double.isFinite(cpu) || cpu <= 0 || memory <= 0) {
                throw new ValidationException("Invalid resource request");
            }

            this.cpu = cpu;
            this.memory = memory;
        }
    }

    static class ResourceLimit {
        final double cpu;
        final int memory;

        ResourceLimit(double cpu, int memory) {
            if (!Double.isFinite(cpu) || cpu <= 0 || memory <= 0) {
                throw new ValidationException("Invalid resource limits");
            }

            this.cpu = cpu;
            this.memory = memory;
        }

        void validate(ResourceRequest request) {
            if (request.cpu > cpu || request.memory > memory) {
                throw new ValidationException(
                    "Resource requests exceed configured limits"
                );
            }
        }
    }

    static final class Node {
        final String name;
        final double cpuCapacity;
        final int memoryCapacity;

        private double allocatedCpu;
        private int allocatedMemory;

        private final Map<String, ResourceRequest> allocations =
            new HashMap<>();

        Node(String name, double cpuCapacity, int memoryCapacity) {
            if (name == null || name.isBlank() ||
                !Double.isFinite(cpuCapacity) || cpuCapacity <= 0 ||
                memoryCapacity <= 0) {
                throw new ValidationException("Invalid node");
            }

            this.name = name;
            this.cpuCapacity = cpuCapacity;
            this.memoryCapacity = memoryCapacity;
        }

        synchronized boolean canAllocate(ResourceRequest request) {
            return allocatedCpu + request.cpu <= cpuCapacity + 1e-9
                && allocatedMemory + request.memory <= memoryCapacity;
        }

        synchronized void allocate(
            String podId,
            ResourceRequest request
        ) {
            if (allocations.containsKey(podId)) {
                throw new KubernetesException("Duplicate allocation");
            }

            if (!canAllocate(request)) {
                throw new CapacityException(
                    "Node capacity exceeded: " + name
                );
            }

            allocatedCpu += request.cpu;
            allocatedMemory += request.memory;
            allocations.put(podId, request);
        }

        synchronized void release(String podId) {
            ResourceRequest request = allocations.remove(podId);

            if (request == null) return;

            allocatedCpu -= request.cpu;
            allocatedMemory -= request.memory;
        }

        synchronized double cpuUtilization() {
            return allocatedCpu / cpuCapacity;
        }

        synchronized int availableMemory() {
            return memoryCapacity - allocatedMemory;
        }

        synchronized String report() {
            return String.format(
                "%s CPU %.2f/%.2f Memory %d/%d MiB",
                name,
                allocatedCpu,
                cpuCapacity,
                allocatedMemory,
                memoryCapacity
            );
        }
    }

    static final class Pod {
        final String id;
        final String namespace;
        final String deploymentKey;
        final Map<String, String> labels;
        final String image;
        final ResourceRequest resources;
        final int revision;
        final Instant createdAt;

        private final Map<Condition, Boolean> conditions =
            new HashMap<>();

        private PodPhase phase;
        private String nodeName;
        private int restartCount;

        Pod(
            String id,
            String namespace,
            String deploymentKey,
            Map<String, String> labels,
            String image,
            ResourceRequest resources,
            int revision
        ) {
            this.id = id;
            this.namespace = namespace;
            this.deploymentKey = deploymentKey;
            this.labels = Map.copyOf(labels);
            this.image = image;
            this.resources = resources;
            this.revision = revision;
            this.createdAt = Instant.now();

            this.phase = PodPhase.PENDING;

            for (Condition condition : Condition.values()) {
                conditions.put(condition, false);
            }
        }

        void start(String nodeName) {
            this.nodeName = nodeName;
            this.phase = PodPhase.RUNNING;

            conditions.put(Condition.INITIALIZED, true);
            conditions.put(Condition.SCHEDULED, true);
            conditions.put(Condition.READY, true);
        }

        void fail() {
            phase = PodPhase.FAILED;
            conditions.put(Condition.READY, false);
        }

        boolean isReady() {
            return phase == PodPhase.RUNNING
                && conditions.getOrDefault(Condition.READY, false);
        }

        void restart() {
            restartCount++;
            phase = PodPhase.RUNNING;
            conditions.put(Condition.READY, true);
        }

        String getNodeName() {
            return nodeName;
        }

        int getRestartCount() {
            return restartCount;
        }
    }

    static final class DeploymentSpec {
        final String name;
        final String namespace;
        final String image;
        final Map<String, String> labels;
        final Map<String, String> selector;
        final ResourceRequest resources;
        final ResourceLimit limits;
        final int replicas;
        final int maxSurge;
        final int maxUnavailable;
        final DeploymentStrategy strategy;

        DeploymentSpec(
            String name,
            String namespace,
            String image,
            Map<String, String> labels,
            Map<String, String> selector,
            ResourceRequest resources,
            ResourceLimit limits,
            int replicas,
            int maxSurge,
            int maxUnavailable,
            DeploymentStrategy strategy
        ) {
            if (name == null || name.isBlank() ||
                namespace == null || namespace.isBlank() ||
                image == null || image.isBlank()) {
                throw new ValidationException("Invalid deployment identity");
            }

            if (replicas < 0 || maxSurge < 0 || maxUnavailable < 0) {
                throw new ValidationException("Invalid replica configuration");
            }

            if (selector == null || selector.isEmpty()) {
                throw new ValidationException("Empty selector");
            }

            if (!labels.entrySet().containsAll(selector.entrySet())) {
                throw new ValidationException(
                    "Selector does not match template labels"
                );
            }

            if (maxSurge == 0 && maxUnavailable == 0 &&
                strategy == DeploymentStrategy.ROLLING_UPDATE) {
                throw new ValidationException(
                    "Invalid rolling update policy"
                );
            }

            limits.validate(resources);

            this.name = name;
            this.namespace = namespace;
            this.image = image;
            this.labels = Map.copyOf(labels);
            this.selector = Map.copyOf(selector);
            this.resources = resources;
            this.limits = limits;
            this.replicas = replicas;
            this.maxSurge = maxSurge;
            this.maxUnavailable = maxUnavailable;
            this.strategy = Objects.requireNonNull(strategy);
        }

        String key() {
            return namespace + "/" + name;
        }
    }

    static final class Deployment {
        final DeploymentSpec spec;
        String image;
        int desiredReplicas;
        int revision = 1;
        boolean paused;

        final List<String> imageHistory = new ArrayList<>();

        Deployment(DeploymentSpec spec) {
            this.spec = spec;
            this.image = spec.image;
            this.desiredReplicas = spec.replicas;
        }

        String key() {
            return spec.key();
        }
    }

    record ServiceSpec(
        String name,
        String namespace,
        Map<String, String> selector,
        int port,
        int targetPort
    ) {
        ServiceSpec {
            if (name == null || name.isBlank() ||
                namespace == null || namespace.isBlank() ||
                selector == null || selector.isEmpty() ||
                port < 1 || port > 65535 ||
                targetPort < 1 || targetPort > 65535) {
                throw new ValidationException("Invalid Service");
            }

            selector = Map.copyOf(selector);
        }

        String key() {
            return namespace + "/" + name;
        }
    }

    record DeploymentStatus(
        String deployment,
        int desired,
        int current,
        int ready,
        boolean available,
        String image,
        int revision
    ) {}

    static final class Cluster {
        private final Map<String, Node> nodes =
            new LinkedHashMap<>();

        private final Map<String, Deployment> deployments =
            new LinkedHashMap<>();

        private final Map<String, Pod> pods =
            new LinkedHashMap<>();

        private final Map<String, ServiceSpec> services =
            new LinkedHashMap<>();

        private long podSequence = 0;

        synchronized void addNode(Node node) {
            if (nodes.putIfAbsent(node.name, node) != null) {
                throw new ValidationException("Duplicate node");
            }
        }

        synchronized void createDeployment(DeploymentSpec spec) {
            Deployment deployment = new Deployment(spec);

            if (deployments.containsKey(deployment.key())) {
                throw new ValidationException(
                    "Deployment already exists"
                );
            }

            deployments.put(deployment.key(), deployment);

            try {
                reconcile(deployment);
            } catch (RuntimeException error) {
                getDeploymentPods(deployment).forEach(this::releasePod);
                deployments.remove(deployment.key());
                throw error;
            }
        }

        private Node selectNode(ResourceRequest request) {
            return nodes.values().stream()
                .filter(node -> node.canAllocate(request))
                .min(Comparator.comparingDouble(
                    node -> node.cpuUtilization()
                ))
                .orElseThrow(() -> new CapacityException(
                    "No suitable node available"
                ));
        }

        private Pod createPod(
            Deployment deployment,
            String image
        ) {
            String id = deployment.spec.name + "-"
                + UUID.randomUUID().toString().substring(0, 8);

            Node node = selectNode(deployment.spec.resources);

            Pod pod = new Pod(
                id,
                deployment.spec.namespace,
                deployment.key(),
                deployment.spec.labels,
                image,
                deployment.spec.resources,
                deployment.revision
            );

            node.allocate(id, pod.resources);
            pod.start(node.name);

            pods.put(id, pod);
            return pod;
        }

        private void releasePod(Pod pod) {
            Node node = nodes.get(pod.getNodeName());

            if (node != null) {
                node.release(pod.id);
            }

            pods.remove(pod.id);
        }

        private List<Pod> getDeploymentPods(Deployment deployment) {
            return pods.values().stream()
                .filter(pod -> pod.deploymentKey.equals(deployment.key()))
                .collect(Collectors.toCollection(ArrayList::new));
        }

        private void reconcile(Deployment deployment) {
            if (deployment.paused) return;

            List<Pod> current = getDeploymentPods(deployment);

            while (current.size() < deployment.desiredReplicas) {
                current.add(createPod(deployment, deployment.image));
            }

            while (current.size() > deployment.desiredReplicas) {
                releasePod(current.remove(current.size() - 1));
            }
        }

        synchronized void scale(
            String namespace,
            String name,
            int replicas
        ) {
            if (replicas < 0) {
                throw new ValidationException("Negative replicas");
            }

            Deployment deployment = requireDeployment(namespace, name);
            int previous = deployment.desiredReplicas;

            deployment.desiredReplicas = replicas;

            try {
                reconcile(deployment);
            } catch (RuntimeException error) {
                deployment.desiredReplicas = previous;
                throw error;
            }
        }

        private Deployment requireDeployment(
            String namespace,
            String name
        ) {
            String key = namespace + "/" + name;
            Deployment deployment = deployments.get(key);

            if (deployment == null) {
                throw new ResourceNotFoundException(
                    "Deployment not found: " + key
                );
            }

            return deployment;
        }

        synchronized void rollingUpdate(
            String namespace,
            String name,
            String newImage
        ) {
            if (newImage == null || newImage.isBlank()) {
                throw new ValidationException("Invalid image");
            }

            Deployment deployment = requireDeployment(namespace, name);
            String previousImage = deployment.image;
            int previousRevision = deployment.revision;

            List<Pod> oldPods = getDeploymentPods(deployment);

            if (deployment.spec.strategy ==
                DeploymentStrategy.RECREATE) {

                oldPods.forEach(this::releasePod);

                deployment.image = newImage;
                deployment.revision++;

                try {
                    reconcile(deployment);
                } catch (RuntimeException error) {
                    getDeploymentPods(deployment).forEach(this::releasePod);
                    deployment.image = previousImage;
                    deployment.revision = previousRevision;
                    reconcile(deployment);
                    throw error;
                }

            } else {
                List<Pod> replacements = new ArrayList<>();

                try {
                    for (int i = 0;
                         i < deployment.desiredReplicas;
                         i++) {
                        replacements.add(createPod(deployment, newImage));
                    }
                } catch (RuntimeException error) {
                    replacements.forEach(this::releasePod);
                    throw error;
                }

                deployment.imageHistory.add(previousImage);
                deployment.image = newImage;
                deployment.revision++;

                for (Pod pod : replacements) {
                    pods.get(pod.id);
                }

                oldPods.forEach(this::releasePod);
            }
        }

        synchronized void rollback(String namespace, String name) {
            Deployment deployment = requireDeployment(namespace, name);

            if (deployment.imageHistory.isEmpty()) {
                throw new ValidationException("No revision to roll back");
            }

            String previous = deployment.imageHistory.get(
                deployment.imageHistory.size() - 1
            );

            rollingUpdate(namespace, name, previous);

            deployment.imageHistory.remove(
                deployment.imageHistory.size() - 1
            );
        }

        synchronized void addService(ServiceSpec service) {
            if (services.putIfAbsent(service.key(), service) != null) {
                throw new ValidationException("Duplicate service");
            }
        }

        synchronized List<String> getEndpoints(
            String namespace,
            String serviceName
        ) {
            ServiceSpec service = services.get(
                namespace + "/" + serviceName
            );

            if (service == null) {
                throw new ResourceNotFoundException("Service not found");
            }

            return pods.values().stream()
                .filter(Pod::isReady)
                .filter(pod -> pod.namespace.equals(namespace))
                .filter(pod -> pod.labels.entrySet().containsAll(
                    service.selector.entrySet()
                ))
                .map(pod -> pod.id)
                .sorted()
                .toList();
        }

        synchronized void simulateFailure(String podId) {
            Pod pod = pods.get(podId);

            if (pod == null) {
                throw new ResourceNotFoundException("Pod not found");
            }

            Deployment deployment = deployments.get(pod.deploymentKey);

            releasePod(pod);

            if (deployment != null) {
                reconcile(deployment);
            }
        }

        synchronized int autoscale(
            String namespace,
            String name,
            double observedCPU,
            double targetCPU,
            int minimum,
            int maximum
        ) {
            if (!Double.isFinite(observedCPU) ||
                observedCPU < 0 ||
                !Double.isFinite(targetCPU) ||
                targetCPU <= 0 ||
                minimum < 0 ||
                maximum < minimum) {
                throw new ValidationException("Invalid autoscaling inputs");
            }

            Deployment deployment = requireDeployment(namespace, name);

            int desired = (int) Math.ceil(
                deployment.desiredReplicas * observedCPU / targetCPU
            );

            desired = Math.max(minimum, Math.min(maximum, desired));

            scale(namespace, name, desired);
            return desired;
        }

        synchronized DeploymentStatus status(
            String namespace,
            String name
        ) {
            Deployment deployment = requireDeployment(namespace, name);

            List<Pod> current = getDeploymentPods(deployment);

            int ready = (int) current.stream()
                .filter(Pod::isReady)
                .count();

            return new DeploymentStatus(
                deployment.key(),
                deployment.desiredReplicas,
                current.size(),
                ready,
                ready >= deployment.desiredReplicas,
                deployment.image,
                deployment.revision
            );
        }

        synchronized void report() {
            System.out.println("\nNODES");

            nodes.values().forEach(
                node -> System.out.println(node.report())
            );

            System.out.println("\nPODS");

            pods.values().forEach(pod ->
                System.out.printf(
                    "%s | %s | %s | Ready=%s | Node=%s%n",
                    pod.id,
                    pod.image,
                    pod.phase,
                    pod.isReady(),
                    pod.getNodeName()
                )
            );

            System.out.println("\nDEPLOYMENTS");

            deployments.values().forEach(deployment ->
                System.out.println(
                    status(
                        deployment.spec.namespace,
                        deployment.spec.name
                    )
                )
            );
        }
    }

    public static void main(String[] args) {
        try {
            Cluster cluster = new Cluster();

            cluster.addNode(new Node("worker-1", 8, 8192));
            cluster.addNode(new Node("worker-2", 8, 8192));

            ResourceRequest requests = new ResourceRequest(0.5, 256);
            ResourceLimit limits = new ResourceLimit(1.0, 512);

            DeploymentSpec specification = new DeploymentSpec(
                "orders-api",
                "production",
                "registry.example.com/orders:1.0",
                Map.of("app", "orders-api", "tier", "backend"),
                Map.of("app", "orders-api"),
                requests,
                limits,
                3,
                3,
                0,
                DeploymentStrategy.ROLLING_UPDATE
            );

            cluster.createDeployment(specification);

            cluster.addService(new ServiceSpec(
                "orders-service",
                "production",
                Map.of("app", "orders-api"),
                80,
                8080
            ));

            System.out.println("INITIAL STATUS");
            cluster.report();

            System.out.println("\nSERVICE ENDPOINTS");
            cluster.getEndpoints(
                "production",
                "orders-service"
            ).forEach(System.out::println);

            System.out.println("\nMANUAL SCALING");
            cluster.scale("production", "orders-api", 5);

            System.out.println("\nAUTOSCALING");
            System.out.println(
                "Desired replicas: " +
                cluster.autoscale(
                    "production",
                    "orders-api",
                    90,
                    60,
                    2,
                    8
                )
            );

            System.out.println("\nROLLING UPDATE");
            cluster.rollingUpdate(
                "production",
                "orders-api",
                "registry.example.com/orders:2.0"
            );

            cluster.report();

            System.out.println("\nFAILURE RECOVERY");

            DeploymentStatus current = cluster.status(
                "production",
                "orders-api"
            );

            System.out.println(current);

            String failedPod = cluster.getEndpoints(
                "production",
                "orders-service"
            ).get(0);

            cluster.simulateFailure(failedPod);

            cluster.report();

            System.out.println("\nEDGE CASE VALIDATION");

            try {
                cluster.scale("production", "orders-api", -1);
            } catch (ValidationException exception) {
                System.out.println(
                    "Rejected invalid scaling: " + exception.getMessage()
                );
            }

            System.out.println("\nEnterprise cluster simulation completed.");

        } catch (KubernetesException exception) {
            System.err.println(
                "Cluster operation failed: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
