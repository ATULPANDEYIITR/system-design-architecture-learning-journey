#include <algorithm>
#include <cassert>
#include <cmath>
#include <cstdint>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace std;

enum class ContainerState {
    Created,
    Running,
    Paused,
    Stopped,
    Failed,
    Removed
};

enum class RestartPolicy {
    No,
    Always,
    OnFailure,
    UnlessStopped
};

enum class CheckStatus {
    Pending,
    Passed,
    Failed
};

enum class Severity {
    Low,
    Medium,
    High,
    Critical
};

string toString(ContainerState state) {
    switch (state) {
        case ContainerState::Created: return "CREATED";
        case ContainerState::Running: return "RUNNING";
        case ContainerState::Paused: return "PAUSED";
        case ContainerState::Stopped: return "STOPPED";
        case ContainerState::Failed: return "FAILED";
        case ContainerState::Removed: return "REMOVED";
    }
    throw logic_error("Unknown container state");
}

string toString(RestartPolicy policy) {
    switch (policy) {
        case RestartPolicy::No: return "NO";
        case RestartPolicy::Always: return "ALWAYS";
        case RestartPolicy::OnFailure: return "ON_FAILURE";
        case RestartPolicy::UnlessStopped: return "UNLESS_STOPPED";
    }
    throw logic_error("Unknown restart policy");
}

struct ImageLayer {
    string name;
    size_t sizeBytes;
    string contentDigest;
};

struct Image {
    string name;
    string tag;
    string digest;
    string architecture;
    Severity maximumSeverity;
    int vulnerabilityCount;
    vector<ImageLayer> layers;

    size_t sizeBytes() const {
        size_t total = 0;
        for (const auto& layer : layers) {
            total += layer.sizeBytes;
        }
        return total;
    }

    string reference() const {
        return name + ":" + tag;
    }
};

struct ResourceLimits {
    double cpuCores;
    int memoryMB;
};

struct PortMapping {
    int hostPort;
    int containerPort;
    string protocol = "tcp";
};

struct StatusCheck {
    string name;
    CheckStatus status;
};

struct Review {
    string reviewer;
    bool approved;
    string comment;
};

struct Container {
    string id;
    string name;
    string imageDigest;
    string imageReference;
    ResourceLimits resources;
    vector<PortMapping> ports;
    RestartPolicy restartPolicy;
    ContainerState state = ContainerState::Created;
    vector<StatusCheck> checks;
    vector<Review> reviews;
    int restartCount = 0;
    int exitCode = 0;
    string health = "starting";
};

struct HostCapacity {
    double cpuCores;
    int memoryMB;
};

struct GovernancePolicy {
    int maximumVulnerabilities = 0;
    Severity maximumAllowedSeverity = Severity::Low;
    int requiredApprovals = 1;
    bool requireAllChecks = true;
    bool enforceDigestPinning = true;
    bool prohibitPrivileged = true;
    bool requireNonRoot = true;
    bool requireReadOnlyRoot = true;
    set<int> allowedHostPorts = {8080, 8443};
};

struct DeploymentConfiguration {
    bool privileged = false;
    bool runsAsRoot = false;
    bool readOnlyRoot = true;
    bool digestPinned = true;
};

struct EligibilityResult {
    bool eligible = false;
    vector<string> violations;
};

class ContainerEngine {
private:
    HostCapacity capacity;
    GovernancePolicy policy;

    double usedCPU = 0;
    int usedMemory = 0;

    unordered_map<string, Image> images;
    unordered_map<string, Container> containers;
    unordered_map<string, string> containerNames;

    map<string, set<string>> networks;
    map<string, map<string, string>> volumes;

    vector<string> audit;

    static void validateName(const string& name) {
        if (name.empty() || name.size() > 64) {
            throw invalid_argument("Invalid resource name");
        }

        for (unsigned char c : name) {
            if (
                !isalnum(c) &&
                c != '-' &&
                c != '_' &&
                c != '.'
            ) {
                throw invalid_argument("Invalid resource name");
            }
        }
    }

    static void validateResources(const ResourceLimits& limits) {
        if (
            !isfinite(limits.cpuCores) ||
            limits.cpuCores <= 0 ||
            limits.cpuCores > 64 ||
            limits.memoryMB < 16 ||
            limits.memoryMB > 1048576
        ) {
            throw invalid_argument("Invalid resource allocation");
        }
    }

    void record(const string& event) {
        audit.push_back(event);
    }

    void releaseResources(Container& container) {
        usedCPU -= container.resources.cpuCores;
        usedMemory -= container.resources.memoryMB;

        if (abs(usedCPU) < 1e-9) {
            usedCPU = 0;
        }

        if (usedMemory < 0) {
            throw logic_error("Resource accounting corruption");
        }
    }

    Container& getContainer(const string& identifier) {
        string id = identifier;

        auto nameIt = containerNames.find(identifier);

        if (nameIt != containerNames.end()) {
            id = nameIt->second;
        }

        auto it = containers.find(id);

        if (
            it == containers.end() ||
            it->second.state == ContainerState::Removed
        ) {
            throw out_of_range("Container not found");
        }

        return it->second;
    }

    bool portAvailable(
        const vector<PortMapping>& candidate,
        const string& excluded = ""
    ) const {
        for (const auto& port : candidate) {
            for (const auto& [id, container] : containers) {
                if (
                    id == excluded ||
                    container.state == ContainerState::Removed
                ) {
                    continue;
                }

                for (const auto& existing : container.ports) {
                    if (
                        existing.hostPort == port.hostPort &&
                        existing.protocol == port.protocol
                    ) {
                        return false;
                    }
                }
            }
        }

        return true;
    }

public:
    ContainerEngine(
        HostCapacity host,
        GovernancePolicy governance
    ) : capacity(host), policy(std::move(governance)) {
        if (
            host.cpuCores <= 0 ||
            host.memoryMB <= 0 ||
            policy.requiredApprovals < 0 ||
            policy.maximumVulnerabilities < 0
        ) {
            throw invalid_argument("Invalid engine configuration");
        }
    }

    void registerImage(Image image) {
        validateName(image.name);
        validateName(image.tag);

        if (image.layers.empty()) {
            throw invalid_argument("Image must contain layers");
        }

        if (image.digest.empty()) {
            throw invalid_argument("Image digest is required");
        }

        if (
            image.vulnerabilityCount < 0 ||
            image.architecture.empty()
        ) {
            throw invalid_argument("Invalid image metadata");
        }

        const string reference = image.reference();

        if (images.count(reference)) {
            throw runtime_error("Image reference already exists");
        }

        images.emplace(reference, std::move(image));

        record("IMAGE_REGISTERED:" + reference);
    }

    const Image& getImage(const string& reference) const {
        auto it = images.find(reference);

        if (it == images.end()) {
            throw out_of_range("Image not found");
        }

        return it->second;
    }

    void createNetwork(const string& name) {
        validateName(name);

        if (networks.count(name)) {
            throw runtime_error("Network already exists");
        }

        networks.emplace(name, set<string>());

        record("NETWORK_CREATED:" + name);
    }

    void createVolume(const string& name) {
        validateName(name);

        if (volumes.count(name)) {
            throw runtime_error("Volume already exists");
        }

        volumes.emplace(name, map<string, string>());

        record("VOLUME_CREATED:" + name);
    }

    void writeVolume(
        const string& volume,
        const string& path,
        const string& data
    ) {
        auto it = volumes.find(volume);

        if (it == volumes.end()) {
            throw out_of_range("Volume not found");
        }

        if (
            path.empty() ||
            path.front() != '/' ||
            path.find("..") != string::npos
        ) {
            throw invalid_argument("Invalid volume path");
        }

        it->second[path] = data;

        record("VOLUME_WRITE:" + volume);
    }

    string readVolume(
        const string& volume,
        const string& path
    ) const {
        auto volumeIt = volumes.find(volume);

        if (volumeIt == volumes.end()) {
            throw out_of_range("Volume not found");
        }

        auto fileIt = volumeIt->second.find(path);

        if (fileIt == volumeIt->second.end()) {
            throw out_of_range("Volume file not found");
        }

        return fileIt->second;
    }

    EligibilityResult evaluateDeployment(
        const string& imageReference,
        const ResourceLimits& resources,
        const vector<PortMapping>& ports,
        const DeploymentConfiguration& configuration
    ) const {
        EligibilityResult result;

        const Image& image = getImage(imageReference);

        validateResources(resources);

        if (
            image.vulnerabilityCount >
            policy.maximumVulnerabilities
        ) {
            result.violations.push_back(
                "IMAGE_VULNERABILITY_LIMIT_EXCEEDED"
            );
        }

        if (
            static_cast<int>(image.maximumSeverity) >
            static_cast<int>(policy.maximumAllowedSeverity)
        ) {
            result.violations.push_back(
                "IMAGE_SEVERITY_POLICY_VIOLATION"
            );
        }

        if (
            policy.enforceDigestPinning &&
            !configuration.digestPinned
        ) {
            result.violations.push_back("IMAGE_DIGEST_NOT_PINNED");
        }

        if (policy.prohibitPrivileged && configuration.privileged) {
            result.violations.push_back("PRIVILEGED_MODE_PROHIBITED");
        }

        if (policy.requireNonRoot && configuration.runsAsRoot) {
            result.violations.push_back("ROOT_EXECUTION_PROHIBITED");
        }

        if (
            policy.requireReadOnlyRoot &&
            !configuration.readOnlyRoot
        ) {
            result.violations.push_back("WRITABLE_ROOT_FILESYSTEM");
        }

        for (const auto& port : ports) {
            if (
                port.hostPort < 1 ||
                port.hostPort > 65535 ||
                port.containerPort < 1 ||
                port.containerPort > 65535 ||
                (port.protocol != "tcp" && port.protocol != "udp")
            ) {
                result.violations.push_back("INVALID_PORT_MAPPING");
                continue;
            }

            if (!policy.allowedHostPorts.count(port.hostPort)) {
                result.violations.push_back(
                    "HOST_PORT_NOT_ALLOWED:" +
                    to_string(port.hostPort)
                );
            }
        }

        result.eligible = result.violations.empty();

        return result;
    }

    string createContainer(
        const string& name,
        const string& imageReference,
        ResourceLimits resources,
        vector<PortMapping> ports,
        RestartPolicy restartPolicy,
        DeploymentConfiguration configuration
    ) {
        validateName(name);

        if (containerNames.count(name)) {
            throw runtime_error("Container name already exists");
        }

        const Image& image = getImage(imageReference);

        if (image.architecture != "amd64") {
            throw runtime_error("Host architecture mismatch");
        }

        EligibilityResult admission = evaluateDeployment(
            imageReference,
            resources,
            ports,
            configuration
        );

        if (!admission.eligible) {
            string message = "Deployment rejected: ";

            for (const string& violation : admission.violations) {
                message += violation + "; ";
            }

            throw runtime_error(message);
        }

        if (!portAvailable(ports)) {
            throw runtime_error("Host port conflict");
        }

        static uint64_t nextId = 1;

        string id = "container-" + to_string(nextId++);

        Container container;

        container.id = id;
        container.name = name;
        container.imageDigest = image.digest;
        container.imageReference = imageReference;
        container.resources = resources;
        container.ports = std::move(ports);
        container.restartPolicy = restartPolicy;

        containers.emplace(id, std::move(container));
        containerNames[name] = id;

        record("CONTAINER_CREATED:" + name);

        return id;
    }

    void start(const string& identifier) {
        Container& container = getContainer(identifier);

        if (
            container.state != ContainerState::Created &&
            container.state != ContainerState::Stopped &&
            container.state != ContainerState::Failed
        ) {
            throw logic_error("Invalid start transition");
        }

        const auto limits = container.resources;

        if (usedCPU + limits.cpuCores > capacity.cpuCores + 1e-9) {
            throw runtime_error("Insufficient CPU capacity");
        }

        if (usedMemory + limits.memoryMB > capacity.memoryMB) {
            throw runtime_error("Insufficient memory capacity");
        }

        usedCPU += limits.cpuCores;
        usedMemory += limits.memoryMB;

        container.state = ContainerState::Running;
        container.health = "healthy";

        record("CONTAINER_STARTED:" + container.name);
    }

    void pause(const string& identifier) {
        Container& container = getContainer(identifier);

        if (container.state != ContainerState::Running) {
            throw logic_error("Only running containers can pause");
        }

        container.state = ContainerState::Paused;

        record("CONTAINER_PAUSED:" + container.name);
    }

    void resume(const string& identifier) {
        Container& container = getContainer(identifier);

        if (container.state != ContainerState::Paused) {
            throw logic_error("Container is not paused");
        }

        container.state = ContainerState::Running;

        record("CONTAINER_RESUMED:" + container.name);
    }

    void stop(const string& identifier, int exitCode = 0) {
        Container& container = getContainer(identifier);

        if (
            container.state != ContainerState::Running &&
            container.state != ContainerState::Paused
        ) {
            throw logic_error("Container is not active");
        }

        if (exitCode < 0 || exitCode > 255) {
            throw invalid_argument("Invalid process exit code");
        }

        releaseResources(container);

        container.exitCode = exitCode;
        container.state = exitCode == 0
            ? ContainerState::Stopped
            : ContainerState::Failed;

        container.health = "stopped";

        record("CONTAINER_STOPPED:" + container.name);
    }

    void simulateFailure(const string& identifier, int exitCode) {
        Container& container = getContainer(identifier);

        RestartPolicy restartPolicy = container.restartPolicy;

        stop(identifier, exitCode);

        bool restart =
            restartPolicy == RestartPolicy::Always ||
            (
                restartPolicy == RestartPolicy::OnFailure &&
                exitCode != 0
            ) ||
            (
                restartPolicy == RestartPolicy::UnlessStopped &&
                exitCode != 0
            );

        if (restart) {
            container.restartCount++;
            start(identifier);
        }
    }

    void setHealth(const string& identifier, bool healthy) {
        Container& container = getContainer(identifier);

        if (container.state != ContainerState::Running) {
            throw logic_error("Health check requires running container");
        }

        container.health = healthy ? "healthy" : "unhealthy";

        record("HEALTH_CHECK:" + container.name);
    }

    void connectNetwork(
        const string& identifier,
        const string& networkName
    ) {
        Container& container = getContainer(identifier);

        auto network = networks.find(networkName);

        if (network == networks.end()) {
            throw out_of_range("Network not found");
        }

        network->second.insert(container.id);

        record("NETWORK_CONNECTED:" + container.name);
    }

    void removeContainer(const string& identifier) {
        Container& container = getContainer(identifier);

        if (
            container.state == ContainerState::Running ||
            container.state == ContainerState::Paused
        ) {
            releaseResources(container);
        }

        container.state = ContainerState::Removed;
        container.health = "removed";

        containerNames.erase(container.name);

        for (auto& [name, members] : networks) {
            members.erase(container.id);
        }

        record("CONTAINER_REMOVED:" + container.name);
    }

    void addStatusCheck(
        const string& identifier,
        const string& name,
        CheckStatus status
    ) {
        Container& container = getContainer(identifier);

        if (name.empty()) {
            throw invalid_argument("Status check name is required");
        }

        auto existing = find_if(
            container.checks.begin(),
            container.checks.end(),
            [&](const StatusCheck& check) {
                return check.name == name;
            }
        );

        if (existing == container.checks.end()) {
            container.checks.push_back({name, status});
        } else {
            existing->status = status;
        }
    }

    void addReview(
        const string& identifier,
        string reviewer,
        bool approved,
        string comment
    ) {
        Container& container = getContainer(identifier);

        validateName(reviewer, "reviewer");

        auto existing = find_if(
            container.reviews.begin(),
            container.reviews.end(),
            [&](const Review& review) {
                return review.reviewer == reviewer;
            }
        );

        Review review{
            std::move(reviewer),
            approved,
            std::move(comment)
        };

        if (existing == container.reviews.end()) {
            container.reviews.push_back(std::move(review));
        } else {
            *existing = std::move(review);
        }
    }

    EligibilityResult evaluateGovernance(
        const string& identifier
    ) {
        Container& container = getContainer(identifier);

        EligibilityResult result;

        int approvals = 0;

        set<string> reviewers;

        for (const auto& review : container.reviews) {
            if (!reviewers.insert(review.reviewer).second) {
                result.violations.push_back("DUPLICATE_REVIEWER");
                continue;
            }

            if (review.approved) {
                approvals++;
            }
        }

        if (approvals < policy.requiredApprovals) {
            result.violations.push_back("INSUFFICIENT_APPROVALS");
        }

        for (const auto& check : container.checks) {
            if (check.status != CheckStatus::Passed) {
                result.violations.push_back(
                    "STATUS_CHECK_NOT_PASSED:" + check.name
                );
            }
        }

        result.eligible = result.violations.empty();

        return result;
    }

    void printReport() const {
        cout << "\n===== CONTAINER ENGINE REPORT =====\n";

        cout << fixed << setprecision(2);

        cout << "CPU: " << usedCPU
             << " / " << capacity.cpuCores << "\n";

        cout << "Memory: " << usedMemory
             << " / " << capacity.memoryMB << " MB\n";

        for (const auto& [id, container] : containers) {
            if (container.state == ContainerState::Removed) {
                continue;
            }

            cout << "\nContainer: " << container.name
                 << "\nState: " << toString(container.state)
                 << "\nImage: " << container.imageReference
                 << "\nHealth: " << container.health
                 << "\nRestarts: " << container.restartCount
                 << "\n";
        }

        cout << "\nAudit events: " << audit.size() << "\n";
    }

    double getUsedCPU() const {
        return usedCPU;
    }

    int getUsedMemory() const {
        return usedMemory;
    }
};

int main() {
    try {
        HostCapacity host{8.0, 16384};

        GovernancePolicy policy;

        policy.maximumVulnerabilities = 0;
        policy.maximumAllowedSeverity = Severity::Low;
        policy.requiredApprovals = 2;
        policy.requireAllChecks = true;
        policy.allowedHostPorts = {8080, 8443};

        ContainerEngine engine(host, policy);

        Image image;

        image.name = "enterprise/api";
        image.tag = "1.0.0";
        image.digest = "sha256:enterprise-api-001";
        image.architecture = "amd64";
        image.maximumSeverity = Severity::Low;
        image.vulnerabilityCount = 0;

        image.layers = {
            {"base-runtime", 102400, "layer-a"},
            {"dependencies", 204800, "layer-b"},
            {"application", 51200, "layer-c"}
        };

        engine.registerImage(image);

        cout << "Image: " << image.reference() << "\n";
        cout << "Image size: " << image.sizeBytes() << " bytes\n";

        engine.createNetwork("backend");
        engine.createVolume("database-data");

        engine.writeVolume(
            "database-data",
            "/data/settings.json",
            "{\"mode\":\"production\"}"
        );

        ResourceLimits resources{2.0, 1024};

        vector<PortMapping> ports{
            {8080, 8000, "tcp"}
        };

        DeploymentConfiguration configuration;

        configuration.privileged = false;
        configuration.runsAsRoot = false;
        configuration.readOnlyRoot = true;
        configuration.digestPinned = true;

        EligibilityResult admission = engine.evaluateDeployment(
            image.reference(),
            resources,
            ports,
            configuration
        );

        if (!admission.eligible) {
            throw runtime_error("Deployment admission failed");
        }

        string containerId = engine.createContainer(
            "api-production",
            image.reference(),
            resources,
            ports,
            RestartPolicy::OnFailure,
            configuration
        );

        engine.addReview(
            containerId,
            "security-reviewer",
            true,
            "Security requirements satisfied"
        );

        engine.addReview(
            containerId,
            "platform-reviewer",
            true,
            "Runtime configuration accepted"
        );

        engine.addStatusCheck(
            containerId,
            "image-scan",
            CheckStatus::Passed
        );

        engine.addStatusCheck(
            containerId,
            "configuration-validation",
            CheckStatus::Passed
        );

        EligibilityResult governance =
            engine.evaluateGovernance(containerId);

        cout << "\nGovernance eligibility: "
             << (governance.eligible ? "APPROVED" : "REJECTED")
             << "\n";

        for (const string& violation : governance.violations) {
            cout << "Violation: " << violation << "\n";
        }

        if (!governance.eligible) {
            throw runtime_error("Governance requirements failed");
        }

        engine.start(containerId);

        engine.connectNetwork(containerId, "backend");

        engine.setHealth(containerId, true);

        engine.pause(containerId);
        engine.resume(containerId);

        engine.simulateFailure(containerId, 1);

        engine.printReport();

        engine.stop(containerId, 0);

        engine.removeContainer(containerId);

        assert(engine.getUsedCPU() == 0);
        assert(engine.getUsedMemory() == 0);

        assert(
            engine.readVolume(
                "database-data",
                "/data/settings.json"
            ) == "{\"mode\":\"production\"}"
        );

        // Verify security admission rejects privileged containers.
        configuration.privileged = true;

        EligibilityResult rejected = engine.evaluateDeployment(
            image.reference(),
            resources,
            ports,
            configuration
        );

        assert(!rejected.eligible);

        // Verify resource accounting prevents overcommitment.
        ResourceLimits excessive{9.0, 1024};

        bool invalidResourceRejected = false;

        try {
            engine.evaluateDeployment(
                image.reference(),
                excessive,
                ports,
                configuration
            );
        } catch (const invalid_argument&) {
            invalidResourceRejected = true;
        }

        assert(invalidResourceRejected);

        cout << "\nAll governance and lifecycle assertions passed.\n";

    } catch (const exception& error) {
        cerr << "ENGINE ERROR: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
