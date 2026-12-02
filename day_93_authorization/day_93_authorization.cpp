#include <algorithm>
#include <ctime>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

// ============================================================
// 1. DOMAIN MODEL
// ============================================================

enum class Effect {
    ALLOW,
    DENY
};

enum class Decision {
    ALLOW,
    DENY
};

struct Permission {
    string resource;
    string action;

    bool operator<(const Permission& other) const {
        return tie(resource, action) <
               tie(other.resource, other.action);
    }

    bool operator==(const Permission& other) const {
        return resource == other.resource &&
               action == other.action;
    }
};

struct Subject {
    string id;
    string department;
    int clearance;
    set<string> roles;
    bool active = true;
};

struct Resource {
    string id;
    string type;
    string owner;
    string department;
    int classification;
};

struct Environment {
    int hour;
    bool mfaVerified;
    bool trustedDevice;
    bool internalNetwork;
};

struct AuthorizationRequest {
    string subjectId;
    string resourceId;
    string action;
    Environment environment;
};

struct PolicyResult {
    Decision decision;
    string reason;
    vector<string> matchedPolicies;
};

struct AuditRecord {
    string subjectId;
    string resourceId;
    string action;
    Decision decision;
    string reason;
};

// ============================================================
// 2. ROLE MANAGEMENT
// ============================================================

class RoleManager {
private:
    map<string, set<Permission>> permissions;
    map<string, set<string>> inheritance;
    map<string, set<string>> assignments;

    bool reaches(
        const string& current,
        const string& target,
        set<string>& visited
    ) const {
        if (current == target) return true;

        if (!visited.insert(current).second) {
            return false;
        }

        auto it = inheritance.find(current);

        if (it == inheritance.end()) return false;

        for (const auto& parent : it->second) {
            if (reaches(parent, target, visited)) {
                return true;
            }
        }

        return false;
    }

public:
    void createRole(const string& role) {
        if (role.empty()) {
            throw invalid_argument("Role cannot be empty");
        }

        if (permissions.count(role)) {
            throw invalid_argument("Duplicate role");
        }

        permissions[role] = {};
        inheritance[role] = {};
    }

    void grant(
        const string& role,
        const Permission& permission
    ) {
        if (!permissions.count(role)) {
            throw invalid_argument("Unknown role");
        }

        permissions[role].insert(permission);
    }

    void assign(const string& user, const string& role) {
        if (!permissions.count(role)) {
            throw invalid_argument("Unknown role");
        }

        assignments[user].insert(role);
    }

    void inherit(
        const string& child,
        const string& parent
    ) {
        if (!permissions.count(child) ||
            !permissions.count(parent)) {
            throw invalid_argument("Unknown role");
        }

        if (child == parent) {
            throw invalid_argument("Self inheritance");
        }

        set<string> visited;

        if (reaches(parent, child, visited)) {
            throw invalid_argument(
                "Role inheritance cycle"
            );
        }

        inheritance[child].insert(parent);
    }

    set<string> effectiveRoles(
        const string& user
    ) const {
        set<string> result;
        vector<string> stack;

        auto it = assignments.find(user);

        if (it != assignments.end()) {
            stack.assign(it->second.begin(), it->second.end());
        }

        while (!stack.empty()) {
            string role = stack.back();
            stack.pop_back();

            if (!result.insert(role).second) {
                continue;
            }

            auto parent = inheritance.find(role);

            if (parent != inheritance.end()) {
                for (const auto& item : parent->second) {
                    stack.push_back(item);
                }
            }
        }

        return result;
    }

    set<Permission> effectivePermissions(
        const string& user
    ) const {
        set<Permission> result;

        for (const auto& role : effectiveRoles(user)) {
            const auto& rolePermissions = permissions.at(role);

            result.insert(
                rolePermissions.begin(),
                rolePermissions.end()
            );
        }

        return result;
    }

    bool hasPermission(
        const string& user,
        const Permission& permission
    ) const {
        return effectivePermissions(user).count(permission) > 0;
    }
};

// ============================================================
// 3. ABAC POLICY ENGINE
// ============================================================

class Policy {
public:
    string id;
    string resourceType;
    string action;
    Effect effect;

    function<bool(
        const Subject&,
        const Resource&,
        const Environment&
    )> condition;

    Policy(
        string policyId,
        string type,
        string operation,
        Effect policyEffect,
        function<bool(
            const Subject&,
            const Resource&,
            const Environment&
        )> predicate
    ) :
        id(move(policyId)),
        resourceType(move(type)),
        action(move(operation)),
        effect(policyEffect),
        condition(move(predicate)) {

        if (id.empty() || resourceType.empty() ||
            action.empty() || !condition) {
            throw invalid_argument("Invalid policy definition");
        }
    }

    bool applies(
        const Resource& resource,
        const string& operation
    ) const {
        return (
            (resourceType == "*" ||
             resourceType == resource.type) &&
            (action == "*" || action == operation)
        );
    }
};

// ============================================================
// 4. AUTHORIZATION AND MERGE-STYLE POLICY EVALUATION
// ============================================================

class AuthorizationEngine {
private:
    map<string, Subject> subjects;
    map<string, Resource> resources;
    vector<Policy> policies;
    RoleManager roleManager;
    vector<AuditRecord> audit;

    void record(const AuditRecord& entry) {
        audit.push_back(entry);
    }

public:
    RoleManager& roles() {
        return roleManager;
    }

    void registerSubject(const Subject& subject) {
        if (subject.id.empty() ||
            subject.clearance < 0 ||
            subject.clearance > 5) {
            throw invalid_argument("Invalid subject");
        }

        subjects[subject.id] = subject;
    }

    void registerResource(const Resource& resource) {
        if (resource.id.empty() ||
            resource.classification < 0 ||
            resource.classification > 5) {
            throw invalid_argument("Invalid resource");
        }

        resources[resource.id] = resource;
    }

    void addPolicy(const Policy& policy) {
        auto duplicate = find_if(
            policies.begin(),
            policies.end(),
            [&](const Policy& existing) {
                return existing.id == policy.id;
            }
        );

        if (duplicate != policies.end()) {
            throw invalid_argument("Duplicate policy ID");
        }

        policies.push_back(policy);
    }

    PolicyResult authorize(
        const AuthorizationRequest& request
    ) {
        PolicyResult result{
            Decision::DENY,
            "Authorization denied",
            {}
        };

        auto subjectIt = subjects.find(request.subjectId);
        auto resourceIt = resources.find(request.resourceId);

        if (subjectIt == subjects.end() ||
            resourceIt == resources.end() ||
            request.action.empty()) {

            result.reason = "Unknown identity or resource";

            record({
                request.subjectId,
                request.resourceId,
                request.action,
                result.decision,
                result.reason
            });

            return result;
        }

        const Subject& subject = subjectIt->second;
        const Resource& resource = resourceIt->second;

        if (!subject.active) {
            result.reason = "Inactive account";
            record({
                request.subjectId,
                request.resourceId,
                request.action,
                result.decision,
                result.reason
            });
            return result;
        }

        if (request.environment.hour < 0 ||
            request.environment.hour > 23) {
            result.reason = "Invalid environment";
            record({
                request.subjectId,
                request.resourceId,
                request.action,
                result.decision,
                result.reason
            });
            return result;
        }

        vector<const Policy*> applicable;

        for (const auto& policy : policies) {
            if (policy.applies(resource, request.action)) {
                applicable.push_back(&policy);
            }
        }

        bool failedCondition = false;
        bool explicitDeny = false;
        bool abacAllow = false;

        for (const Policy* policy : applicable) {
            bool matched = false;

            try {
                matched = policy->condition(
                    subject,
                    resource,
                    request.environment
                );
            } catch (const exception&) {
                matched = false;
            }

            if (!matched) {
                failedCondition = true;
                continue;
            }

            result.matchedPolicies.push_back(policy->id);

            if (policy->effect == Effect::DENY) {
                explicitDeny = true;
            } else {
                abacAllow = true;
            }
        }

        if (explicitDeny) {
            result.reason = "Explicit deny policy";
        }
        else if (failedCondition) {
            result.reason = "One or more ABAC conditions failed";
        }
        else {
            bool rbacAllow = roleManager.hasPermission(
                subject.id,
                {resource.type, request.action}
            );

            if (rbacAllow || abacAllow) {
                result.decision = Decision::ALLOW;
                result.reason = rbacAllow
                    ? "RBAC permission granted"
                    : "ABAC policy granted";
            } else {
                result.reason = "No applicable permission";
            }
        }

        record({
            request.subjectId,
            request.resourceId,
            request.action,
            result.decision,
            result.reason
        });

        return result;
    }

    void printAudit() const {
        cout << "\nAUDIT LOG\n";

        for (const auto& entry : audit) {
            cout
                << entry.subjectId << " | "
                << entry.resourceId << " | "
                << entry.action << " | "
                << (
                    entry.decision == Decision::ALLOW
                    ? "ALLOW"
                    : "DENY"
                )
                << " | "
                << entry.reason
                << '\n';
        }
    }

    void printStatistics() const {
        int allowed = 0;

        for (const auto& entry : audit) {
            if (entry.decision == Decision::ALLOW) {
                ++allowed;
            }
        }

        cout << "\nSTATISTICS\n";
        cout << "Total: " << audit.size() << '\n';
        cout << "Allowed: " << allowed << '\n';
        cout << "Denied: " << audit.size() - allowed << '\n';
    }
};

// ============================================================
// 5. SYSTEM CONFIGURATION
// ============================================================

AuthorizationEngine configureSystem() {
    AuthorizationEngine engine;

    auto& roles = engine.roles();

    roles.createRole("EMPLOYEE");
    roles.createRole("MANAGER");
    roles.createRole("ADMIN");
    roles.createRole("SECURITY_ADMIN");

    roles.inherit("MANAGER", "EMPLOYEE");

    roles.grant(
        "EMPLOYEE",
        {"document", "read"}
    );

    roles.grant(
        "MANAGER",
        {"document", "update"}
    );

    roles.grant(
        "ADMIN",
        {"document", "delete"}
    );

    roles.grant(
        "SECURITY_ADMIN",
        {"document", "read"}
    );

    engine.registerSubject({
        "U201", "FINANCE", 2, {"EMPLOYEE"}, true
    });

    engine.registerSubject({
        "U202", "FINANCE", 4, {"MANAGER"}, true
    });

    engine.registerSubject({
        "U203", "SECURITY", 5, {"SECURITY_ADMIN"}, true
    });

    engine.registerSubject({
        "U204", "IT", 5, {"ADMIN"}, true
    });

    engine.registerResource({
        "DOC201", "document", "U201", "FINANCE", 2
    });

    engine.registerResource({
        "DOC202", "document", "U202", "FINANCE", 4
    });

    engine.registerResource({
        "DOC203", "document", "U203", "SECURITY", 5
    });

    engine.addPolicy(Policy(
        "P_DEPARTMENT",
        "document",
        "read",
        Effect::ALLOW,
        [](const Subject& s, const Resource& r,
           const Environment&) {
            return s.department == r.department ||
                   s.id == r.owner;
        }
    ));

    engine.addPolicy(Policy(
        "P_CLASSIFICATION",
        "document",
        "read",
        Effect::ALLOW,
        [](const Subject& s, const Resource& r,
           const Environment&) {
            return s.clearance >= r.classification;
        }
    ));

    engine.addPolicy(Policy(
        "P_MFA",
        "document",
        "delete",
        Effect::ALLOW,
        [](const Subject&, const Resource&,
           const Environment& e) {
            return e.mfaVerified;
        }
    ));

    engine.addPolicy(Policy(
        "P_TRUSTED_DEVICE",
        "document",
        "delete",
        Effect::ALLOW,
        [](const Subject&, const Resource&,
           const Environment& e) {
            return e.trustedDevice && e.internalNetwork;
        }
    ));

    engine.addPolicy(Policy(
        "P_WORKING_HOURS",
        "document",
        "delete",
        Effect::ALLOW,
        [](const Subject&, const Resource&,
           const Environment& e) {
            return e.hour >= 8 && e.hour < 19;
        }
    ));

    return engine;
}

// ============================================================
// 6. TEST AND EXECUTION
// ============================================================

void runTests(AuthorizationEngine& engine) {
    AuthorizationRequest valid{
        "U201",
        "DOC201",
        "read",
        {10, true, true, true}
    };

    AuthorizationRequest classificationFailure{
        "U201",
        "DOC203",
        "read",
        {10, true, true, true}
    };

    AuthorizationRequest secureDelete{
        "U204",
        "DOC201",
        "delete",
        {10, true, true, true}
    };

    AuthorizationRequest insecureDelete{
        "U204",
        "DOC201",
        "delete",
        {22, false, false, false}
    };

    auto a = engine.authorize(valid);
    auto b = engine.authorize(classificationFailure);
    auto c = engine.authorize(secureDelete);
    auto d = engine.authorize(insecureDelete);

    if (a.decision != Decision::ALLOW ||
        b.decision != Decision::DENY ||
        c.decision != Decision::ALLOW ||
        d.decision != Decision::DENY) {
        throw runtime_error("Authorization test failed");
    }

    cout << "All authorization assertions passed.\n";
}

int main() {
    try {
        AuthorizationEngine engine = configureSystem();

        cout << "RBAC / ABAC AUTHORIZATION ENGINE\n";
        cout << "================================\n";

        runTests(engine);

        vector<AuthorizationRequest> requests = {
            {"U201", "DOC201", "read", {10, true, true, true}},
            {"U201", "DOC203", "read", {10, true, true, true}},
            {"U202", "DOC202", "update", {11, true, true, true}},
            {"U204", "DOC201", "delete", {10, true, true, true}},
            {"U204", "DOC201", "delete", {22, false, false, false}}
        };

        cout << "\nAUTHORIZATION DECISIONS\n";

        for (const auto& request : requests) {
            auto result = engine.authorize(request);

            cout
                << left << setw(8) << request.subjectId
                << setw(9) << request.resourceId
                << setw(10) << request.action
                << (
                    result.decision == Decision::ALLOW
                    ? "ALLOW"
                    : "DENY"
                )
                << " | "
                << result.reason
                << '\n';
        }

        engine.printStatistics();
        engine.printAudit();

    } catch (const exception& error) {
        cerr << "System error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
