#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Cloud Computing Fundamentals
 * IaaS, PaaS and SaaS
 *
 * C++17 cloud infrastructure governance engine.
 *
 * Models:
 * - Cloud service classifications
 * - Resource provisioning
 * - Resource lifecycle
 * - Capacity allocation
 * - Budget enforcement
 * - Security compliance
 * - Shared responsibility
 * - Service availability
 * - Merge-free resource state transitions
 */

enum class ServiceModel {
    IAAS,
    PAAS,
    SAAS
};

enum class ResourceState {
    REQUESTED,
    RUNNING,
    STOPPED,
    FAILED,
    TERMINATED
};

enum class Responsibility {
    PROVIDER,
    CUSTOMER,
    SHARED
};

std::string toString(ServiceModel model) {
    switch (model) {
        case ServiceModel::IAAS: return "IaaS";
        case ServiceModel::PAAS: return "PaaS";
        case ServiceModel::SAAS: return "SaaS";
    }

    throw std::invalid_argument("Unknown service model");
}

std::string toString(ResourceState state) {
    switch (state) {
        case ResourceState::REQUESTED: return "REQUESTED";
        case ResourceState::RUNNING: return "RUNNING";
        case ResourceState::STOPPED: return "STOPPED";
        case ResourceState::FAILED: return "FAILED";
        case ResourceState::TERMINATED: return "TERMINATED";
    }

    throw std::invalid_argument("Unknown resource state");
}

std::string toString(Responsibility responsibility) {
    switch (responsibility) {
        case Responsibility::PROVIDER: return "PROVIDER";
        case Responsibility::CUSTOMER: return "CUSTOMER";
        case Responsibility::SHARED: return "SHARED";
    }

    throw std::invalid_argument("Unknown responsibility");
}

struct Pricing {
    double cpuHourly;
    double memoryHourly;
    double storageMonthly;
};

struct Resource {
    std::string id;
    std::string name;
    ServiceModel model;

    int cpu;
    int memoryGB;
    int storageGB;
    int monthlyHours;

    Pricing pricing;

    bool encryptionEnabled;
    bool mfaEnabled;
    bool backupEnabled;
    bool publicAccess;

    ResourceState state = ResourceState::REQUESTED;
};

struct CostBreakdown {
    double compute;
    double memory;
    double storage;
    double total;
};

struct SecurityResult {
    bool compliant;
    std::vector<std::string> findings;
};

struct ResponsibilityRule {
    std::string component;
    Responsibility responsibleParty;
};

class CloudEngine {
private:
    std::map<std::string, Resource> resources_;
    double budget_;
    int maximumCPU_;
    int maximumMemoryGB_;

    static void validate(const Resource& resource) {
        if (resource.id.empty() || resource.name.empty()) {
            throw std::invalid_argument(
                "Resource ID and name are required"
            );
        }

        if (resource.cpu < 1 || resource.cpu > 256) {
            throw std::invalid_argument("Invalid CPU allocation");
        }

        if (resource.memoryGB < 1 || resource.memoryGB > 4096) {
            throw std::invalid_argument("Invalid memory allocation");
        }

        if (resource.storageGB < 1 || resource.storageGB > 100000) {
            throw std::invalid_argument("Invalid storage allocation");
        }

        if (resource.monthlyHours < 0 || resource.monthlyHours > 744) {
            throw std::invalid_argument("Invalid monthly operating hours");
        }

        const Pricing& p = resource.pricing;

        if (
            !std::isfinite(p.cpuHourly) ||
            !std::isfinite(p.memoryHourly) ||
            !std::isfinite(p.storageMonthly) ||
            p.cpuHourly < 0 ||
            p.memoryHourly < 0 ||
            p.storageMonthly < 0
        ) {
            throw std::invalid_argument("Invalid pricing configuration");
        }
    }

public:
    explicit CloudEngine(
        double budget,
        int maximumCPU,
        int maximumMemoryGB
    )
        : budget_(budget),
          maximumCPU_(maximumCPU),
          maximumMemoryGB_(maximumMemoryGB) {

        if (
            !std::isfinite(budget) ||
            budget < 0 ||
            maximumCPU < 1 ||
            maximumMemoryGB < 1
        ) {
            throw std::invalid_argument("Invalid engine configuration");
        }
    }

    static CostBreakdown calculateCost(const Resource& resource) {
        validate(resource);

        const double compute =
            resource.cpu *
            resource.pricing.cpuHourly *
            resource.monthlyHours;

        const double memory =
            resource.memoryGB *
            resource.pricing.memoryHourly *
            resource.monthlyHours;

        const double storage =
            resource.storageGB *
            resource.pricing.storageMonthly;

        return {
            compute,
            memory,
            storage,
            compute + memory + storage
        };
    }

    double projectedCost() const {
        double total = 0;

        for (const auto& entry : resources_) {
            const Resource& resource = entry.second;

            if (
                resource.state != ResourceState::TERMINATED &&
                resource.state != ResourceState::FAILED
            ) {
                total += calculateCost(resource).total;
            }
        }

        return total;
    }

    int allocatedCPU() const {
        int total = 0;

        for (const auto& entry : resources_) {
            const Resource& resource = entry.second;

            if (
                resource.state == ResourceState::RUNNING ||
                resource.state == ResourceState::STOPPED
            ) {
                total += resource.cpu;
            }
        }

        return total;
    }

    int allocatedMemory() const {
        int total = 0;

        for (const auto& entry : resources_) {
            const Resource& resource = entry.second;

            if (
                resource.state == ResourceState::RUNNING ||
                resource.state == ResourceState::STOPPED
            ) {
                total += resource.memoryGB;
            }
        }

        return total;
    }

    void provision(Resource resource) {
        validate(resource);

        if (resources_.count(resource.id)) {
            throw std::runtime_error("Duplicate resource ID");
        }

        if (
            projectedCost() + calculateCost(resource).total > budget_
        ) {
            throw std::runtime_error("Monthly budget exceeded");
        }

        if (
            allocatedCPU() + resource.cpu > maximumCPU_ ||
            allocatedMemory() + resource.memoryGB > maximumMemoryGB_
        ) {
            throw std::runtime_error("Cloud capacity exceeded");
        }

        resource.state = ResourceState::RUNNING;

        resources_.emplace(resource.id, std::move(resource));
    }

    Resource& getResource(const std::string& id) {
        auto iterator = resources_.find(id);

        if (iterator == resources_.end()) {
            throw std::runtime_error("Resource not found");
        }

        return iterator->second;
    }

    void stop(const std::string& id) {
        Resource& resource = getResource(id);

        if (resource.state != ResourceState::RUNNING) {
            throw std::runtime_error("Resource is not running");
        }

        resource.state = ResourceState::STOPPED;
    }

    void start(const std::string& id) {
        Resource& resource = getResource(id);

        if (resource.state != ResourceState::STOPPED) {
            throw std::runtime_error("Resource is not stopped");
        }

        if (
            allocatedCPU() + resource.cpu > maximumCPU_ ||
            allocatedMemory() + resource.memoryGB > maximumMemoryGB_
        ) {
            throw std::runtime_error("Insufficient capacity to restart");
        }

        resource.state = ResourceState::RUNNING;
    }

    void terminate(const std::string& id) {
        Resource& resource = getResource(id);

        if (resource.state == ResourceState::TERMINATED) {
            throw std::runtime_error("Resource already terminated");
        }

        resource.state = ResourceState::TERMINATED;
    }

    static SecurityResult evaluateSecurity(const Resource& resource) {
        SecurityResult result{true, {}};

        if (!resource.encryptionEnabled) {
            result.findings.push_back("Encryption is disabled");
        }

        if (!resource.mfaEnabled) {
            result.findings.push_back("MFA is disabled");
        }

        if (!resource.backupEnabled) {
            result.findings.push_back("Backup is disabled");
        }

        if (resource.publicAccess) {
            result.findings.push_back(
                "Public access requires authorization"
            );
        }

        result.compliant = result.findings.empty();

        return result;
    }

    static std::vector<ResponsibilityRule> responsibility(
        ServiceModel model
    ) {
        std::vector<ResponsibilityRule> rules;

        auto add = [&](const std::string& component,
                       Responsibility party) {
            rules.push_back({component, party});
        };

        add("Physical infrastructure", Responsibility::PROVIDER);
        add("Physical network", Responsibility::PROVIDER);
        add("Virtualization", Responsibility::PROVIDER);

        if (model == ServiceModel::IAAS) {
            add("Operating system", Responsibility::CUSTOMER);
            add("Middleware", Responsibility::CUSTOMER);
            add("Application", Responsibility::CUSTOMER);
            add("Data", Responsibility::CUSTOMER);
        } else if (model == ServiceModel::PAAS) {
            add("Operating system", Responsibility::PROVIDER);
            add("Middleware", Responsibility::PROVIDER);
            add("Application runtime", Responsibility::PROVIDER);
            add("Application", Responsibility::CUSTOMER);
            add("Data", Responsibility::CUSTOMER);
            add("Identity configuration", Responsibility::SHARED);
        } else {
            add("Operating system", Responsibility::PROVIDER);
            add("Middleware", Responsibility::PROVIDER);
            add("Application", Responsibility::PROVIDER);
            add("Data protection", Responsibility::SHARED);
            add("Identity configuration", Responsibility::SHARED);
        }

        return rules;
    }

    void printInventory() const {
        std::cout << "\nCLOUD RESOURCE INVENTORY\n";

        for (const auto& entry : resources_) {
            const Resource& resource = entry.second;
            const CostBreakdown cost = calculateCost(resource);

            std::cout
                << "\nResource: " << resource.name
                << "\nID: " << resource.id
                << "\nModel: " << toString(resource.model)
                << "\nState: " << toString(resource.state)
                << "\nCPU: " << resource.cpu
                << "\nMemory: " << resource.memoryGB << " GB"
                << "\nStorage: " << resource.storageGB << " GB"
                << "\nEstimated monthly cost: $"
                << std::fixed << std::setprecision(2)
                << cost.total << '\n';

            const SecurityResult security =
                evaluateSecurity(resource);

            std::cout
                << "Security: "
                << (security.compliant ? "COMPLIANT" : "NON-COMPLIANT")
                << '\n';

            for (const std::string& finding : security.findings) {
                std::cout << "  - " << finding << '\n';
            }
        }
    }

    void printCapacity() const {
        std::cout
            << "\nCAPACITY UTILIZATION\n"
            << "Allocated CPU: " << allocatedCPU()
            << "/" << maximumCPU_ << '\n'
            << "Allocated memory: " << allocatedMemory()
            << "/" << maximumMemoryGB_ << " GB\n"
            << "Projected monthly expenditure: $"
            << std::fixed << std::setprecision(2)
            << projectedCost()
            << "/" << budget_ << '\n';
    }
};

void testEngine() {
    CloudEngine engine(5000, 64, 256);

    Resource resource{
        "test-001",
        "Test Server",
        ServiceModel::IAAS,
        2,
        8,
        100,
        100,
        {0.05, 0.006, 0.12},
        true,
        true,
        true,
        false
    };

    engine.provision(resource);

    engine.stop("test-001");
    engine.start("test-001");
    engine.terminate("test-001");

    bool rejected = false;

    try {
        Resource invalid = resource;
        invalid.id = "invalid-001";
        invalid.cpu = 0;
        engine.provision(invalid);
    } catch (const std::invalid_argument&) {
        rejected = true;
    }

    if (!rejected) {
        throw std::runtime_error("Invalid resource was accepted");
    }

    std::cout << "\nAll C++ tests passed.\n";
}

int main() {
    try {
        CloudEngine engine(
            10000.0,
            128,
            512
        );

        const Pricing pricing{0.05, 0.006, 0.12};

        Resource virtualMachine{
            "iaas-001",
            "Production Virtual Machine",
            ServiceModel::IAAS,
            4,
            16,
            200,
            200,
            pricing,
            true,
            true,
            true,
            false
        };

        Resource applicationPlatform{
            "paas-001",
            "Managed Application Runtime",
            ServiceModel::PAAS,
            2,
            8,
            100,
            180,
            {0.06, 0.008, 0.15},
            true,
            true,
            true,
            false
        };

        Resource softwareService{
            "saas-001",
            "Business Software Subscription",
            ServiceModel::SAAS,
            1,
            4,
            50,
            150,
            {0.03, 0.004, 0.10},
            false,
            false,
            false,
            false
        };

        engine.provision(virtualMachine);
        engine.provision(applicationPlatform);
        engine.provision(softwareService);

        engine.printInventory();
        engine.printCapacity();

        std::cout << "\nSHARED RESPONSIBILITY MODEL\n";

        for (ServiceModel model : {
            ServiceModel::IAAS,
            ServiceModel::PAAS,
            ServiceModel::SAAS
        }) {
            std::cout << "\n" << toString(model) << '\n';

            for (const auto& rule : CloudEngine::responsibility(model)) {
                std::cout
                    << rule.component
                    << " -> "
                    << toString(rule.responsibleParty)
                    << '\n';
            }
        }

        testEngine();

        return 0;

    } catch (const std::exception& error) {
        std::cerr
            << "Cloud engine error: "
            << error.what()
            << '\n';

        return 1;
    }
}
