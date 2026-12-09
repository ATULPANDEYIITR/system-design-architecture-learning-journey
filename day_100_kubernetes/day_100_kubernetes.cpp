#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <numeric>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

enum class PodPhase {
    Pending,
    Running,
    Failed,
    Succeeded
};

enum class MergeStrategy {
    RollingUpdate,
    Recreate
};

string phaseName(PodPhase phase) {
    switch (phase) {
        case PodPhase::Pending: return "Pending";
        case PodPhase::Running: return "Running";
        case PodPhase::Failed: return "Failed";
        case PodPhase::Succeeded: return "Succeeded";
    }
    return "Unknown";
}

struct ResourceRequest {
    double cpu;
    int memory;

    void validate() const {
        if (!isfinite(cpu) || cpu <= 0 || memory <= 0) {
            throw invalid_argument("Invalid resource request");
        }
    }
};

struct ResourceCapacity {
    double cpu;
    int memory;
};

class Node {
private:
    string name;
    ResourceCapacity capacity;
    double allocatedCpu = 0.0;
    int allocatedMemory = 0;
    set<string> allocatedPods;

public:
    Node(
        string nodeName,
        double cpu,
        int memory
    ) : name(move(nodeName)), capacity{cpu, memory} {
        if (name.empty() || !isfinite(cpu) || cpu <= 0 || memory <= 0) {
            throw invalid_argument("Invalid node specification");
        }
    }

    bool canAllocate(const ResourceRequest& request) const {
        return (
            allocatedCpu + request.cpu <= capacity.cpu + 1e-9 &&
            allocatedMemory + request.memory <= capacity.memory
        );
    }

    void allocate(
        const string& podId,
        const ResourceRequest& request
    ) {
        if (allocatedPods.count(podId)) {
            throw logic_error("Duplicate pod allocation");
        }

        if (!canAllocate(request)) {
            throw runtime_error("Node capacity exhausted: " + name);
        }

        allocatedCpu += request.cpu;
        allocatedMemory += request.memory;
        allocatedPods.insert(podId);
    }

    void release(
        const string& podId,
        const ResourceRequest& request
    ) {
        if (allocatedPods.erase(podId) == 0) return;

        allocatedCpu = max(0.0, allocatedCpu - request.cpu);
        allocatedMemory = max(0, allocatedMemory - request.memory);
    }

    const string& getName() const {
        return name;
    }

    double getFreeCpu() const {
        return capacity.cpu - allocatedCpu;
    }

    int getFreeMemory() const {
        return capacity.memory - allocatedMemory;
    }

    void print() const {
        cout << name
             << " CPU " << allocatedCpu << "/" << capacity.cpu
             << " Memory " << allocatedMemory << "/"
             << capacity.memory << " MiB\n";
    }
};

struct Pod {
    string id;
    string deployment;
    string image;
    string node;
    map<string, string> labels;
    ResourceRequest resources;
    PodPhase phase = PodPhase::Pending;
    bool ready = false;
    int revision = 1;
};

struct Deployment {
    string name;
    string namespace;
    string image;
    map<string, string> labels;
    map<string, string> selector;
    ResourceRequest resources;
    int desiredReplicas = 0;
    int revision = 1;
    int maxSurge = 1;
    int maxUnavailable = 0;
    MergeStrategy strategy = MergeStrategy::RollingUpdate;
    vector<string> imageHistory;
};

struct Service {
    string name;
    string namespace;
    map<string, string> selector;
    int port;
    int targetPort;
};

struct Status {
    int desired;
    int current;
    int ready;
    bool available;
};

class GovernanceEngine {
private:
    map<string, Node> nodes;
    map<string, Deployment> deployments;
    map<string, Pod> pods;
    map<string, Service> services;
    int podSequence = 0;

    static string deploymentKey(
        const string& namespaceName,
        const string& name
    ) {
        return namespaceName + "/" + name;
    }

    bool matches(
        const map<string, string>& labels,
        const map<string, string>& selector
    ) const {
        if (selector.empty()) return false;

        for (const auto& [key, value] : selector) {
            auto it = labels.find(key);

            if (it == labels.end() || it->second != value) {
                return false;
            }
        }

        return true;
    }

    vector<string> deploymentPodIds(
        const string& deploymentName
    ) const {
        vector<string> result;

        for (const auto& [id, pod] : pods) {
            if (pod.deployment == deploymentName) {
                result.push_back(id);
            }
        }

        return result;
    }

    Node* selectNode(const ResourceRequest& request) {
        vector<Node*> candidates;

        for (auto& [name, node] : nodes) {
            if (node.canAllocate(request)) {
                candidates.push_back(&node);
            }
        }

        if (candidates.empty()) {
            throw runtime_error("No node can schedule the requested Pod");
        }

        sort(
            candidates.begin(),
            candidates.end(),
            [](const Node* a, const Node* b) {
                double scoreA =
                    a->getFreeCpu() / 8.0 +
                    a->getFreeMemory() / 8192.0;

                double scoreB =
                    b->getFreeCpu() / 8.0 +
                    b->getFreeMemory() / 8192.0;

                return scoreA < scoreB;
            }
        );

        return candidates.front();
    }

    Pod createPod(
        const Deployment& deployment,
        const string& image
    ) {
        string id = deployment.name + "-" +
                    to_string(++podSequence);

        Node* node = selectNode(deployment.resources);
        node->allocate(id, deployment.resources);

        Pod pod;
        pod.id = id;
        pod.deployment = deploymentKey(
            deployment.namespace, deployment.name
        );
        pod.image = image;
        pod.node = node->getName();
        pod.labels = deployment.labels;
        pod.resources = deployment.resources;
        pod.phase = PodPhase::Running;
        pod.ready = true;
        pod.revision = deployment.revision;

        return pod;
    }

    void releasePod(const string& id) {
        auto it = pods.find(id);

        if (it == pods.end()) return;

        auto node = nodes.find(it->second.node);

        if (node != nodes.end()) {
            node->second.release(id, it->second.resources);
        }

        pods.erase(it);
    }

    void reconcile(const string& key) {
        auto it = deployments.find(key);

        if (it == deployments.end()) {
            throw runtime_error("Deployment not found");
        }

        Deployment& deployment = it->second;
        vector<string> current = deploymentPodIds(key);

        while (static_cast<int>(current.size()) <
               deployment.desiredReplicas) {
            Pod pod = createPod(deployment, deployment.image);
            current.push_back(pod.id);
            pods.emplace(pod.id, move(pod));
        }

        while (static_cast<int>(current.size()) >
               deployment.desiredReplicas) {
            releasePod(current.back());
            current.pop_back();
        }
    }

public:
    void addNode(Node node) {
        string name = node.getName();

        if (nodes.count(name)) {
            throw invalid_argument("Duplicate node");
        }

        nodes.emplace(name, move(node));
    }

    void createDeployment(Deployment deployment) {
        const string key = deploymentKey(
            deployment.namespace, deployment.name
        );

        if (deployment.name.empty() ||
            deployment.namespace.empty() ||
            deployment.image.empty()) {
            throw invalid_argument("Invalid deployment identity");
        }

        if (deployment.desiredReplicas < 0) {
            throw invalid_argument("Negative replica count");
        }

        deployment.resources.validate();

        if (deployment.selector.empty() ||
            !matches(deployment.labels, deployment.selector)) {
            throw invalid_argument("Invalid deployment selector");
        }

        if (deployment.maxSurge < 0 ||
            deployment.maxUnavailable < 0) {
            throw invalid_argument("Invalid rolling update settings");
        }

        if (deployment.maxSurge == 0 &&
            deployment.maxUnavailable == 0 &&
            deployment.strategy == MergeStrategy::RollingUpdate) {
            throw invalid_argument("Invalid rolling update allowances");
        }

        if (deployments.count(key)) {
            throw invalid_argument("Deployment already exists");
        }

        deployments.emplace(key, move(deployment));

        try {
            reconcile(key);
        } catch (...) {
            for (const string& id : deploymentPodIds(key)) {
                releasePod(id);
            }

            deployments.erase(key);
            throw;
        }
    }

    void createService(Service service) {
        string key = deploymentKey(service.namespace, service.name);

        if (service.name.empty() ||
            service.namespace.empty() ||
            service.selector.empty() ||
            service.port < 1 || service.port > 65535 ||
            service.targetPort < 1 || service.targetPort > 65535) {
            throw invalid_argument("Invalid service specification");
        }

        if (services.count(key)) {
            throw invalid_argument("Service already exists");
        }

        services.emplace(key, move(service));
    }

    void scale(
        const string& namespaceName,
        const string& name,
        int replicas
    ) {
        if (replicas < 0) {
            throw invalid_argument("Replica count cannot be negative");
        }

        string key = deploymentKey(namespaceName, name);
        auto it = deployments.find(key);

        if (it == deployments.end()) {
            throw runtime_error("Deployment not found");
        }

        int previous = it->second.desiredReplicas;
        it->second.desiredReplicas = replicas;

        try {
            reconcile(key);
        } catch (...) {
            it->second.desiredReplicas = previous;
            throw;
        }

        cout << "Scaled " << key << " from "
             << previous << " to " << replicas << "\n";
    }

    void rollingUpdate(
        const string& namespaceName,
        const string& name,
        const string& newImage
    ) {
        if (newImage.empty()) {
            throw invalid_argument("Image cannot be empty");
        }

        string key = deploymentKey(namespaceName, name);
        auto it = deployments.find(key);

        if (it == deployments.end()) {
            throw runtime_error("Deployment not found");
        }

        Deployment& deployment = it->second;
        string oldImage = deployment.image;
        int oldRevision = deployment.revision;
        vector<string> oldPods = deploymentPodIds(key);

        if (deployment.strategy == MergeStrategy::Recreate) {
            for (const string& id : oldPods) releasePod(id);

            deployment.image = newImage;
            deployment.revision++;

            try {
                reconcile(key);
            } catch (...) {
                for (const string& id : deploymentPodIds(key)) {
                    releasePod(id);
                }

                deployment.image = oldImage;
                deployment.revision = oldRevision;
                reconcile(key);
                throw;
            }
        } else {
            vector<Pod> replacements;

            try {
                for (int i = 0; i < deployment.desiredReplicas; ++i) {
                    Pod replacement = createPod(deployment, newImage);
                    replacement.revision = oldRevision + 1;
                    replacements.push_back(move(replacement));
                }
            } catch (...) {
                for (const Pod& pod : replacements) {
                    nodes.at(pod.node).release(
                        pod.id, pod.resources
                    );
                }
                throw;
            }

            deployment.imageHistory.push_back(oldImage);
            deployment.image = newImage;
            deployment.revision++;

            for (const Pod& pod : replacements) {
                pods.emplace(pod.id, pod);
            }

            for (const string& id : oldPods) {
                releasePod(id);
            }
        }

        cout << "Updated " << key << " to "
             << newImage << "\n";
    }

    void rollback(
        const string& namespaceName,
        const string& name
    ) {
        string key = deploymentKey(namespaceName, name);
        auto it = deployments.find(key);

        if (it == deployments.end()) {
            throw runtime_error("Deployment not found");
        }

        if (it->second.imageHistory.empty()) {
            throw runtime_error("No previous image revision");
        }

        string previous = it->second.imageHistory.back();
        rollingUpdate(namespaceName, name, previous);
        it->second.imageHistory.pop_back();
    }

    void failPod(const string& id) {
        auto it = pods.find(id);

        if (it == pods.end()) {
            throw runtime_error("Pod not found");
        }

        string deploymentName = it->second.deployment;
        releasePod(id);

        cout << "Pod failure detected: " << id << "\n";

        reconcile(deploymentName);
    }

    vector<string> serviceEndpoints(
        const string& namespaceName,
        const string& serviceName
    ) const {
        string key = deploymentKey(namespaceName, serviceName);
        auto it = services.find(key);

        if (it == services.end()) {
            throw runtime_error("Service not found");
        }

        vector<string> endpoints;

        for (const auto& [id, pod] : pods) {
            if (pod.phase == PodPhase::Running &&
                pod.ready &&
                pod.deployment.find(namespaceName + "/") == 0 &&
                matches(pod.labels, it->second.selector)) {
                endpoints.push_back(id);
            }
        }

        return endpoints;
    }

    int autoscale(
        const string& namespaceName,
        const string& name,
        double observedCPU,
        double targetCPU,
        int minimum,
        int maximum
    ) {
        if (!isfinite(observedCPU) ||
            observedCPU < 0 ||
            !isfinite(targetCPU) ||
            targetCPU <= 0 ||
            minimum < 0 ||
            maximum < minimum) {
            throw invalid_argument("Invalid autoscaling parameters");
        }

        string key = deploymentKey(namespaceName, name);
        auto it = deployments.find(key);

        if (it == deployments.end()) {
            throw runtime_error("Deployment not found");
        }

        int current = it->second.desiredReplicas;
        int desired = static_cast<int>(
            ceil(current * observedCPU / targetCPU)
        );

        desired = max(minimum, min(maximum, desired));

        scale(namespaceName, name, desired);
        return desired;
    }

    Status getStatus(const string& key) const {
        auto it = deployments.find(key);

        if (it == deployments.end()) {
            throw runtime_error("Deployment not found");
        }

        int current = 0;
        int ready = 0;

        for (const auto& [id, pod] : pods) {
            if (pod.deployment == key) {
                current++;
                if (pod.ready && pod.phase == PodPhase::Running) {
                    ready++;
                }
            }
        }

        return {
            it->second.desiredReplicas,
            current,
            ready,
            ready >= it->second.desiredReplicas
        };
    }

    void printReport() const {
        cout << "\n=== CLUSTER RESOURCE REPORT ===\n";

        for (const auto& [name, node] : nodes) {
            node.print();
        }

        cout << "\n=== POD REPORT ===\n";

        for (const auto& [id, pod] : pods) {
            cout << left << setw(24) << id
                 << setw(18) << pod.image
                 << setw(14) << phaseName(pod.phase)
                 << "Node: " << pod.node << "\n";
        }

        cout << "\n=== DEPLOYMENT REPORT ===\n";

        for (const auto& [key, deployment] : deployments) {
            Status status = getStatus(key);

            cout << key
                 << " desired=" << status.desired
                 << " current=" << status.current
                 << " ready=" << status.ready
                 << " available=" << boolalpha
                 << status.available << "\n";
        }
    }

    void validateIntegrity() const {
        map<string, pair<double, int>> expected;

        for (const auto& [id, pod] : pods) {
            if (pod.phase == PodPhase::Running && pod.node.empty()) {
                throw logic_error("Running Pod has no node");
            }

            if (pod.phase != PodPhase::Running) {
                throw logic_error("Non-running Pod retained in active set");
            }

            expected[pod.node].first += pod.resources.cpu;
            expected[pod.node].second += pod.resources.memory;
        }

        for (const auto& [name, node] : nodes) {
            if (expected[name].first > node.getFreeCpu() +
                expected[name].first + 1e-9) {
                throw logic_error("CPU accounting failure");
            }
        }
    }
};

int main() {
    try {
        GovernanceEngine cluster;

        cluster.addNode(Node("worker-1", 8.0, 8192));
        cluster.addNode(Node("worker-2", 8.0, 8192));

        Deployment deployment;
        deployment.name = "inventory-api";
        deployment.namespace = "production";
        deployment.image = "registry.example.com/inventory:1.0";
        deployment.labels = {
            {"app", "inventory-api"},
            {"tier", "backend"}
        };
        deployment.selector = {{"app", "inventory-api"}};
        deployment.resources = {0.5, 256};
        deployment.desiredReplicas = 3;
        deployment.maxSurge = 3;
        deployment.maxUnavailable = 0;

        cluster.createDeployment(deployment);

        cluster.createService({
            "inventory-service",
            "production",
            {{"app", "inventory-api"}},
            80,
            8080
        });

        cluster.printReport();

        cout << "\n=== SERVICE DISCOVERY ===\n";

        for (const string& endpoint :
             cluster.serviceEndpoints(
                 "production", "inventory-service"
             )) {
            cout << endpoint << "\n";
        }

        cout << "\n=== HORIZONTAL SCALING ===\n";

        cluster.autoscale(
            "production",
            "inventory-api",
            90,
            60,
            2,
            8
        );

        cout << "\n=== ROLLING UPDATE ===\n";

        cluster.rollingUpdate(
            "production",
            "inventory-api",
            "registry.example.com/inventory:2.0"
        );

        cluster.printReport();

        cout << "\n=== FAILURE RECOVERY ===\n";

        cluster.failPod("inventory-api-1");
        cluster.printReport();

        cluster.validateIntegrity();

        cout << "\n=== VALIDATION TEST ===\n";

        try {
            cluster.scale("production", "inventory-api", -5);
        } catch (const exception& error) {
            cout << "Expected rejection: "
                 << error.what() << "\n";
        }

        cout << "\nCluster simulation completed.\n";

    } catch (const exception& error) {
        cerr << "Cluster error: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
