#include <algorithm>
#include <functional>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
#include <sstream>

using namespace std;

/*
 * Infrastructure as Code: C++17 Declarative Infrastructure Engine.
 *
 * Implements:
 * - Resource domain modeling
 * - Dependency graph resolution
 * - Topological deployment ordering
 * - Declarative configuration comparison
 * - Infrastructure planning
 * - Security and compliance policies
 * - Resource lifecycle operations
 * - Drift detection
 * - Merge-free, deterministic state evaluation
 */

enum class ResourceType {
    Network,
    SecurityGroup,
    Compute,
    Database,
    Storage
};

enum class Action {
    Create,
    Update,
    Replace,
    Delete,
    NoOp
};

enum class ResourceStatus {
    Absent,
    Present
};

string toString(Action action) {
    switch (action) {
        case Action::Create: return "CREATE";
        case Action::Update: return "UPDATE";
        case Action::Replace: return "REPLACE";
        case Action::Delete: return "DELETE";
        case Action::NoOp: return "NO_OP";
    }

    return "UNKNOWN";
}

string toString(ResourceType type) {
    switch (type) {
        case ResourceType::Network: return "NETWORK";
        case ResourceType::SecurityGroup: return "SECURITY_GROUP";
        case ResourceType::Compute: return "COMPUTE";
        case ResourceType::Database: return "DATABASE";
        case ResourceType::Storage: return "STORAGE";
    }

    return "UNKNOWN";
}

using Properties = map<string, string>;

struct Resource {
    string name;
    ResourceType type;
    Properties properties;
    vector<string> dependencies;
    set<string> immutableProperties;
};

struct StateEntry {
    string id;
    Properties properties;
};

struct Change {
    string resourceName;
    Action action;
    Properties desired;
    string reason;
};

class InfrastructureException : public runtime_error {
public:
    explicit InfrastructureException(const string& message)
        : runtime_error(message) {}
};

class Configuration {
private:
    map<string, Resource> resources;

    void validateResource(const Resource& resource) const {
        if (resource.name.empty()) {
            throw InfrastructureException("Resource name is empty");
        }

        for (char character : resource.name) {
            if (!isalnum(static_cast<unsigned char>(character)) &&
                character != '_' && character != '-') {
                throw InfrastructureException(
                    "Invalid resource name: " + resource.name
                );
            }
        }

        if (resource.type == ResourceType::Compute &&
            !resource.properties.count("instance_type")) {
            throw InfrastructureException(
                "Compute instance type is mandatory"
            );
        }

        if (resource.properties.count("password")) {
            throw InfrastructureException(
                "Passwords cannot be embedded in infrastructure state"
            );
        }

        if (resource.properties.count("secret_key")) {
            throw InfrastructureException(
                "Secret keys must use an external secret manager"
            );
        }
    }

public:
    explicit Configuration(vector<Resource> input) {
        for (const auto& resource : input) {
            validateResource(resource);

            if (!resources.emplace(resource.name, resource).second) {
                throw InfrastructureException(
                    "Duplicate resource: " + resource.name
                );
            }
        }

        // Validate the dependency graph during construction.
        deploymentOrder();
    }

    const map<string, Resource>& getResources() const {
        return resources;
    }

    vector<string> deploymentOrder() const {
        map<string, int> color;
        vector<string> order;

        function<void(const string&)> visit =
            [&](const string& name) {
                if (color[name] == 1) {
                    throw InfrastructureException(
                        "Circular dependency detected: " + name
                    );
                }

                if (color[name] == 2) {
                    return;
                }

                auto iterator = resources.find(name);

                if (iterator == resources.end()) {
                    throw InfrastructureException(
                        "Unknown dependency: " + name
                    );
                }

                color[name] = 1;

                for (const string& dependency :
                     iterator->second.dependencies) {
                    if (!resources.count(dependency)) {
                        throw InfrastructureException(
                            "Missing dependency: " + dependency
                        );
                    }

                    visit(dependency);
                }

                color[name] = 2;
                order.push_back(name);
            };

        for (const auto& [name, resource] : resources) {
            visit(name);
        }

        return order;
    }
};

class PolicyEngine {
public:
    vector<string> evaluate(
        const Configuration& configuration
    ) const {
        vector<string> violations;

        int computeCount = 0;

        for (const auto& [name, resource] :
             configuration.getResources()) {

            const auto& properties = resource.properties;

            if (resource.type == ResourceType::Compute) {
                ++computeCount;

                auto region = properties.find("region");

                if (region == properties.end() ||
                    (region->second != "ap-south-1" &&
                     region->second != "ap-southeast-1")) {
                    violations.push_back(
                        name + ": unauthorized or missing region"
                    );
                }
            }

            if (resource.type == ResourceType::Database ||
                resource.type == ResourceType::Storage) {

                auto encryption = properties.find("encryption");

                if (encryption == properties.end() ||
                    encryption->second != "true") {
                    violations.push_back(
                        name + ": encryption must be enabled"
                    );
                }
            }

            if (resource.type == ResourceType::Storage) {
                auto publicAccess = properties.find("public_access");

                if (publicAccess != properties.end() &&
                    publicAccess->second == "true") {
                    violations.push_back(
                        name + ": public storage is prohibited"
                    );
                }
            }
        }

        if (computeCount > 10) {
            violations.push_back(
                "Maximum compute resource count exceeded"
            );
        }

        return violations;
    }
};

class InfrastructureProvider {
private:
    map<string, StateEntry> actual;
    unsigned long nextId = 1;

public:
    void create(
        const string& name,
        const Properties& properties
    ) {
        if (actual.count(name)) {
            throw InfrastructureException(
                "Resource already exists: " + name
            );
        }

        string id = "resource-" + to_string(nextId++);

        actual.emplace(name, StateEntry{id, properties});
    }

    void update(
        const string& name,
        const Properties& properties
    ) {
        auto iterator = actual.find(name);

        if (iterator == actual.end()) {
            throw InfrastructureException(
                "Resource does not exist: " + name
            );
        }

        iterator->second.properties = properties;
    }

    void remove(const string& name) {
        if (!actual.erase(name)) {
            throw InfrastructureException(
                "Cannot remove missing resource: " + name
            );
        }
    }

    const map<string, StateEntry>& getActual() const {
        return actual;
    }

    void injectDrift(
        const string& name,
        const string& property,
        const string& value
    ) {
        auto iterator = actual.find(name);

        if (iterator == actual.end()) {
            throw InfrastructureException(
                "Unknown resource: " + name
            );
        }

        iterator->second.properties[property] = value;
    }
};

class InfrastructureEngine {
private:
    const Configuration& configuration;
    InfrastructureProvider& provider;
    map<string, StateEntry> state;

public:
    InfrastructureEngine(
        const Configuration& config,
        InfrastructureProvider& infrastructureProvider
    ) : configuration(config), provider(infrastructureProvider) {}

    vector<Change> plan() const {
        vector<Change> changes;

        for (const string& name : configuration.deploymentOrder()) {
            const Resource& resource =
                configuration.getResources().at(name);

            auto current = state.find(name);

            if (current == state.end()) {
                changes.push_back({
                    name,
                    Action::Create,
                    resource.properties,
                    "Resource absent from state"
                });

                continue;
            }

            if (current->second.properties == resource.properties) {
                changes.push_back({
                    name,
                    Action::NoOp,
                    resource.properties,
                    "Desired state matches recorded state"
                });

                continue;
            }

            bool immutableChanged = false;

            for (const string& property :
                 resource.immutableProperties) {

                auto oldValue =
                    current->second.properties.find(property);

                auto newValue =
                    resource.properties.find(property);

                if (oldValue == current->second.properties.end() ||
                    newValue == resource.properties.end() ||
                    oldValue->second != newValue->second) {
                    immutableChanged = true;
                    break;
                }
            }

            changes.push_back({
                name,
                immutableChanged ? Action::Replace : Action::Update,
                resource.properties,
                immutableChanged
                    ? "Immutable property changed"
                    : "Mutable configuration changed"
            });
        }

        for (const auto& [name, entry] : state) {
            if (!configuration.getResources().count(name)) {
                changes.push_back({
                    name,
                    Action::Delete,
                    {},
                    "Resource removed from desired configuration"
                });
            }
        }

        return changes;
    }

    vector<string> detectDrift() const {
        vector<string> drift;

        const auto& actual = provider.getActual();

        for (const auto& [name, expected] : state) {
            auto current = actual.find(name);

            if (current == actual.end()) {
                drift.push_back(name + ": resource missing");
            } else if (
                current->second.properties != expected.properties
            ) {
                drift.push_back(name + ": property drift detected");
            }
        }

        return drift;
    }

    void apply() {
        PolicyEngine policy;

        auto violations = policy.evaluate(configuration);

        if (!violations.empty()) {
            ostringstream message;
            message << "Deployment blocked by policy:";

            for (const auto& violation : violations) {
                message << "\n- " << violation;
            }

            throw InfrastructureException(message.str());
        }

        auto changes = plan();

        // Reverse dependency order ensures dependent resources
        // are removed before the resources they depend on.
        vector<string> reverseOrder =
            configuration.deploymentOrder();

        reverse(reverseOrder.begin(), reverseOrder.end());

        vector<Change> ordered;

        for (const auto& change : changes) {
            if (change.action != Action::Delete) {
                ordered.push_back(change);
            }
        }

        for (const string& name : reverseOrder) {
            for (const auto& change : changes) {
                if (change.action == Action::Delete &&
                    change.resourceName == name) {
                    ordered.push_back(change);
                }
            }
        }

        for (const auto& change : ordered) {
            const string& name = change.resourceName;

            switch (change.action) {
                case Action::Create:
                    provider.create(name, change.desired);
                    break;

                case Action::Update:
                    provider.update(name, change.desired);
                    break;

                case Action::Replace:
                    provider.remove(name);
                    provider.create(name, change.desired);
                    break;

                case Action::Delete:
                    provider.remove(name);
                    state.erase(name);
                    break;

                case Action::NoOp:
                    continue;
            }

            if (change.action != Action::Delete) {
                state[name] = provider.getActual().at(name);
            }

            cout << toString(change.action)
                 << " " << name << '\n';
        }
    }

    size_t stateSize() const {
        return state.size();
    }
};

vector<Resource> productionInfrastructure() {
    return {
        {
            "network",
            ResourceType::Network,
            {
                {"cidr", "10.0.0.0/16"},
                {"region", "ap-south-1"}
            },
            {},
            {"cidr"}
        },
        {
            "security",
            ResourceType::SecurityGroup,
            {
                {"https", "443"},
                {"ssh", "restricted"}
            },
            {"network"},
            {}
        },
        {
            "application",
            ResourceType::Compute,
            {
                {"instance_type", "t3.medium"},
                {"region", "ap-south-1"},
                {"monitoring", "true"}
            },
            {"network", "security"},
            {"instance_type"}
        },
        {
            "database",
            ResourceType::Database,
            {
                {"engine", "postgresql"},
                {"encryption", "true"},
                {"storage_gb", "100"}
            },
            {"network"},
            {}
        },
        {
            "backup",
            ResourceType::Storage,
            {
                {"encryption", "true"},
                {"public_access", "false"},
                {"versioning", "true"}
            },
            {},
            {}
        }
    };
}

void runTests() {
    Configuration configuration(productionInfrastructure());

    InfrastructureProvider provider;

    InfrastructureEngine engine(configuration, provider);

    auto initialPlan = engine.plan();

    if (initialPlan.size() != 5) {
        throw runtime_error("Initial plan validation failed");
    }

    engine.apply();

    if (engine.stateSize() != 5) {
        throw runtime_error("Deployment validation failed");
    }

    auto secondPlan = engine.plan();

    for (const auto& change : secondPlan) {
        if (change.action != Action::NoOp) {
            throw runtime_error("Idempotency validation failed");
        }
    }

    provider.injectDrift(
        "application",
        "monitoring",
        "false"
    );

    if (engine.detectDrift().empty()) {
        throw runtime_error("Drift detection failed");
    }

    engine.apply();

    if (!engine.detectDrift().empty()) {
        throw runtime_error("Drift correction failed");
    }

    bool cycleDetected = false;

    try {
        Configuration invalid({
            {
                "first",
                ResourceType::Network,
                {},
                {"second"},
                {}
            },
            {
                "second",
                ResourceType::Network,
                {},
                {"first"},
                {}
            }
        });
    } catch (const InfrastructureException&) {
        cycleDetected = true;
    }

    if (!cycleDetected) {
        throw runtime_error("Cycle detection failed");
    }

    cout << "All C++17 tests passed.\n";
}

int main(int argc, char* argv[]) {
    try {
        if (argc > 1 && string(argv[1]) == "--test") {
            runTests();
            return 0;
        }

        Configuration configuration(productionInfrastructure());

        InfrastructureProvider provider;

        InfrastructureEngine engine(configuration, provider);

        cout << "DECLARATIVE INFRASTRUCTURE PLAN\n";
        cout << "--------------------------------\n";

        for (const auto& change : engine.plan()) {
            cout << toString(change.action)
                 << " " << change.resourceName
                 << " | " << change.reason << '\n';
        }

        cout << "\nAPPLY\n";
        engine.apply();

        cout << "\nDRIFT DETECTION\n";

        auto drift = engine.detectDrift();

        if (drift.empty()) {
            cout << "No infrastructure drift detected.\n";
        } else {
            for (const auto& item : drift) {
                cout << item << '\n';
            }
        }

        cout << "\nManaged resources: "
             << engine.stateSize() << '\n';

        return 0;
    } catch (const exception& error) {
        cerr << "Infrastructure error: "
             << error.what() << '\n';

        return 1;
    }
}
