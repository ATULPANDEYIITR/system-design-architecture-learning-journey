#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Zero Trust Architecture
 * Identity-centric security and least privilege.
 *
 * C++17
 *
 * Implements a repository-independent enterprise access
 * governance engine with:
 * - Identity authentication state
 * - Device trust evaluation
 * - Resource classification
 * - Attribute-based access policies
 * - Risk evaluation
 * - Authentication assurance
 * - Policy Decision Point
 * - Policy Enforcement Point
 * - Short-lived access grants
 * - Continuous authorization
 * - Revocation
 * - Audit reporting
 */

using Clock = std::chrono::system_clock;
using TimePoint = Clock::time_point;
using Minutes = std::chrono::minutes;

// ============================================================
// 1. Domain definitions
// ============================================================

enum class Role {
    Employee,
    SecurityAnalyst,
    Administrator
};

enum class DeviceState {
    Compliant,
    NonCompliant,
    Revoked
};

enum class AuthLevel {
    Password = 1,
    MFA = 2,
    PhishingResistant = 3
};

enum class Action {
    Read,
    Write,
    Delete,
    Execute
};

enum class Decision {
    Allow,
    Deny,
    StepUp
};

enum class Sensitivity {
    Public,
    Internal,
    Confidential,
    Restricted
};

std::string toString(Decision decision) {
    switch (decision) {
        case Decision::Allow: return "ALLOW";
        case Decision::Deny: return "DENY";
        case Decision::StepUp: return "STEP_UP";
    }
    return "UNKNOWN";
}

std::string toString(Action action) {
    switch (action) {
        case Action::Read: return "READ";
        case Action::Write: return "WRITE";
        case Action::Delete: return "DELETE";
        case Action::Execute: return "EXECUTE";
    }
    return "UNKNOWN";
}

// ============================================================
// 2. Identity, device and resource models
// ============================================================

struct Identity {
    std::string id;
    std::string username;
    Role role;
    std::string department;
    AuthLevel authentication;
    bool active;
    bool mfaVerified;
};

struct Device {
    std::string id;
    std::string ownerId;
    DeviceState state;
    bool managed;
    TimePoint lastVerified;
};

struct Resource {
    std::string id;
    std::string name;
    std::string ownerDepartment;
    Sensitivity sensitivity;
};

struct AccessContext {
    std::string sourceIP;
    std::string location;
    int baseRisk;
    bool knownNetwork;
    bool impossibleTravel;
    bool suspiciousBehavior;
    TimePoint requestedAt;
};

struct AccessPolicy {
    std::string id;
    std::string resourceId;
    std::set<Role> allowedRoles;
    std::set<Action> allowedActions;
    AuthLevel minimumAuthentication;
    bool requireManagedDevice;
    bool requireSameDepartment;
    int maximumRisk;
    int sessionMinutes;
};

struct AccessDecision {
    Decision decision;
    std::string reason;
    int riskScore;
    std::string policyId;
};

struct AccessGrant {
    std::string id;
    std::string identityId;
    std::string deviceId;
    std::string resourceId;
    Action action;
    TimePoint issuedAt;
    TimePoint expiresAt;
    bool revoked;
};

struct AuditEvent {
    TimePoint timestamp;
    std::string identityId;
    std::string resourceId;
    Action action;
    Decision decision;
    std::string reason;
};

// ============================================================
// 3. Input validation
// ============================================================

void validateIdentifier(const std::string& value,
                        const std::string& field) {
    if (value.empty() || value.size() > 128) {
        throw std::invalid_argument(
            field + " must contain 1 to 128 characters"
        );
    }
}

void validateRisk(int risk) {
    if (risk < 0 || risk > 100) {
        throw std::invalid_argument(
            "Risk must be between 0 and 100"
        );
    }
}

// ============================================================
// 4. Identity registry
// ============================================================

class IdentityRegistry {
private:
    std::map<std::string, Identity> identities;

public:
    void registerIdentity(const Identity& identity) {
        validateIdentifier(identity.id, "Identity ID");
        validateIdentifier(identity.username, "Username");

        if (identities.count(identity.id)) {
            throw std::runtime_error("Duplicate identity");
        }

        identities.emplace(identity.id, identity);
    }

    const Identity& authenticate(
        const std::string& identityId
    ) const {
        auto it = identities.find(identityId);

        if (it == identities.end()) {
            throw std::runtime_error("Unknown identity");
        }

        if (!it->second.active) {
            throw std::runtime_error("Inactive identity");
        }

        return it->second;
    }

    bool deactivate(const std::string& identityId) {
        auto it = identities.find(identityId);

        if (it == identities.end()) {
            return false;
        }

        it->second.active = false;
        return true;
    }
};

// ============================================================
// 5. Device registry
// ============================================================

class DeviceRegistry {
private:
    std::map<std::string, Device> devices;

public:
    void registerDevice(const Device& device) {
        validateIdentifier(device.id, "Device ID");

        if (devices.count(device.id)) {
            throw std::runtime_error("Duplicate device");
        }

        devices.emplace(device.id, device);
    }

    const Device& verify(
        const std::string& deviceId,
        const std::string& identityId
    ) const {
        auto it = devices.find(deviceId);

        if (it == devices.end()) {
            throw std::runtime_error("Unknown device");
        }

        const Device& device = it->second;

        if (device.ownerId != identityId) {
            throw std::runtime_error(
                "Device ownership mismatch"
            );
        }

        if (device.state == DeviceState::Revoked) {
            throw std::runtime_error("Device revoked");
        }

        if (device.state != DeviceState::Compliant) {
            throw std::runtime_error(
                "Device compliance failure"
            );
        }

        const auto age = Clock::now() - device.lastVerified;

        if (
            age < Clock::duration::zero() ||
            age > Minutes(15)
        ) {
            throw std::runtime_error(
                "Device verification expired"
            );
        }

        return device;
    }

    bool revoke(const std::string& deviceId) {
        auto it = devices.find(deviceId);

        if (it == devices.end()) {
            return false;
        }

        it->second.state = DeviceState::Revoked;
        return true;
    }
};

// ============================================================
// 6. Resource registry
// ============================================================

class ResourceRegistry {
private:
    std::map<std::string, Resource> resources;

public:
    void add(const Resource& resource) {
        validateIdentifier(resource.id, "Resource ID");

        if (resources.count(resource.id)) {
            throw std::runtime_error("Duplicate resource");
        }

        resources.emplace(resource.id, resource);
    }

    const Resource& get(
        const std::string& resourceId
    ) const {
        auto it = resources.find(resourceId);

        if (it == resources.end()) {
            throw std::runtime_error("Unknown resource");
        }

        return it->second;
    }
};

// ============================================================
// 7. Risk evaluation engine
// ============================================================

class RiskEngine {

public:
    int calculate(const AccessContext& context) const {
        validateRisk(context.baseRisk);

        int risk = context.baseRisk;

        if (!context.knownNetwork) {
            risk += 10;
        }

        if (context.location == "UNKNOWN") {
            risk += 15;
        }

        if (context.impossibleTravel) {
            risk += 30;
        }

        if (context.suspiciousBehavior) {
            risk += 25;
        }

        return std::min(risk, 100);
    }
};

// ============================================================
// 8. Policy Decision Point
// ============================================================

class PolicyDecisionPoint {
private:
    std::map<std::string, AccessPolicy> policies;
    RiskEngine riskEngine;

    AccessDecision deny(
        const std::string& reason,
        int risk,
        const std::string& policyId = ""
    ) const {
        return {
            Decision::Deny,
            reason,
            risk,
            policyId
        };
    }

public:
    void addPolicy(const AccessPolicy& policy) {
        validateIdentifier(policy.id, "Policy ID");
        validateIdentifier(policy.resourceId, "Resource ID");

        validateRisk(policy.maximumRisk);

        if (policy.sessionMinutes <= 0 ||
            policy.sessionMinutes > 60) {
            throw std::invalid_argument(
                "Invalid session duration"
            );
        }

        if (policies.count(policy.resourceId)) {
            throw std::runtime_error(
                "Policy already exists for resource"
            );
        }

        policies.emplace(policy.resourceId, policy);
    }

    const AccessPolicy* getPolicy(
        const std::string& resourceId
    ) const {
        auto it = policies.find(resourceId);

        if (it == policies.end()) {
            return nullptr;
        }

        return &it->second;
    }

    AccessDecision evaluate(
        const Identity& identity,
        const Device& device,
        const Resource& resource,
        Action action,
        const AccessContext& context
    ) const {

        int risk = riskEngine.calculate(context);

        if (
            context.requestedAt > Clock::now() + Minutes(1) ||
            Clock::now() - context.requestedAt > Minutes(5)
        ) {
            return deny("Stale request context", risk);
        }

        const AccessPolicy* policy =
            getPolicy(resource.id);

        if (!policy) {
            return deny("No applicable policy", risk);
        }

        if (!identity.active) {
            return deny("Inactive identity", risk, policy->id);
        }

        if (device.state != DeviceState::Compliant) {
            return deny("Untrusted device", risk, policy->id);
        }

        if (device.ownerId != identity.id) {
            return deny(
                "Device ownership mismatch",
                risk,
                policy->id
            );
        }

        if (policy->allowedRoles.count(identity.role) == 0) {
            return deny(
                "Role not authorized",
                risk,
                policy->id
            );
        }

        if (policy->allowedActions.count(action) == 0) {
            return deny(
                "Action not permitted",
                risk,
                policy->id
            );
        }

        if (
            policy->requireManagedDevice &&
            !device.managed
        ) {
            return deny(
                "Managed device required",
                risk,
                policy->id
            );
        }

        if (
            policy->requireSameDepartment &&
            identity.department != resource.ownerDepartment
        ) {
            return deny(
                "Department boundary violation",
                risk,
                policy->id
            );
        }

        if (risk > policy->maximumRisk) {
            return deny(
                "Risk threshold exceeded",
                risk,
                policy->id
            );
        }

        if (
            static_cast<int>(identity.authentication) <
            static_cast<int>(policy->minimumAuthentication)
        ) {
            return {
                Decision::StepUp,
                "Stronger authentication required",
                risk,
                policy->id
            };
        }

        if (
            policy->minimumAuthentication >= AuthLevel::MFA &&
            !identity.mfaVerified
        ) {
            return {
                Decision::StepUp,
                "MFA verification required",
                risk,
                policy->id
            };
        }

        return {
            Decision::Allow,
            "All security conditions satisfied",
            risk,
            policy->id
        };
    }
};

// ============================================================
// 9. Policy Enforcement Point and grants
// ============================================================

class PolicyEnforcementPoint {
private:
    const IdentityRegistry& identityRegistry;
    const DeviceRegistry& deviceRegistry;
    const ResourceRegistry& resourceRegistry;
    const PolicyDecisionPoint& pdp;

    std::map<std::string, AccessGrant> grants;
    std::vector<AuditEvent> auditEvents;

    std::uint64_t sequence = 1;

    std::string generateGrantId() {
        return "ZT-GRANT-" + std::to_string(sequence++);
    }

public:
    PolicyEnforcementPoint(
        const IdentityRegistry& identities,
        const DeviceRegistry& devices,
        const ResourceRegistry& resources,
        const PolicyDecisionPoint& decisionPoint
    )
        : identityRegistry(identities),
          deviceRegistry(devices),
          resourceRegistry(resources),
          pdp(decisionPoint) {}

    AccessDecision requestAccess(
        const std::string& identityId,
        const std::string& deviceId,
        const std::string& resourceId,
        Action action,
        const AccessContext& context
    ) {

        AccessDecision result;

        try {
            const Identity& identity =
                identityRegistry.authenticate(identityId);

            const Device& device =
                deviceRegistry.verify(deviceId, identityId);

            const Resource& resource =
                resourceRegistry.get(resourceId);

            result = pdp.evaluate(
                identity,
                device,
                resource,
                action,
                context
            );

            if (result.decision == Decision::Allow) {
                const AccessPolicy* policy =
                    pdp.getPolicy(resourceId);

                if (!policy) {
                    throw std::runtime_error(
                        "Policy disappeared during evaluation"
                    );
                }

                const auto now = Clock::now();

                AccessGrant grant{
                    generateGrantId(),
                    identityId,
                    deviceId,
                    resourceId,
                    action,
                    now,
                    now + Minutes(policy->sessionMinutes),
                    false
                };

                grants.emplace(grant.id, grant);
            }

        } catch (const std::exception& error) {
            result = {
                Decision::Deny,
                error.what(),
                0,
                ""
            };
        }

        auditEvents.push_back({
            Clock::now(),
            identityId,
            resourceId,
            action,
            result.decision,
            result.reason
        });

        return result;
    }

    bool validateGrant(
        const std::string& grantId,
        const std::string& identityId,
        const std::string& deviceId,
        const std::string& resourceId,
        Action action
    ) const {

        auto it = grants.find(grantId);

        if (it == grants.end()) {
            return false;
        }

        const AccessGrant& grant = it->second;

        return (
            !grant.revoked &&
            Clock::now() < grant.expiresAt &&
            grant.identityId == identityId &&
            grant.deviceId == deviceId &&
            grant.resourceId == resourceId &&
            grant.action == action
        );
    }

    bool revokeGrant(const std::string& grantId) {
        auto it = grants.find(grantId);

        if (it == grants.end()) {
            return false;
        }

        it->second.revoked = true;
        return true;
    }

    std::size_t revokeIdentity(const std::string& identityId) {
        std::size_t count = 0;

        for (auto& [id, grant] : grants) {
            if (
                grant.identityId == identityId &&
                !grant.revoked
            ) {
                grant.revoked = true;
                ++count;
            }
        }

        return count;
    }

    const std::vector<AuditEvent>& getAuditEvents() const {
        return auditEvents;
    }

    std::size_t activeGrantCount() const {
        const auto now = Clock::now();

        return std::count_if(
            grants.begin(),
            grants.end(),
            [&](const auto& item) {
                const auto& grant = item.second;

                return !grant.revoked &&
                       now < grant.expiresAt;
            }
        );
    }
};

// ============================================================
// 10. Test and reporting utilities
// ============================================================

void require(bool condition, const std::string& message) {
    if (!condition) {
        throw std::runtime_error(
            "TEST FAILED: " + message
        );
    }
}

void printReport(
    const std::vector<AuditEvent>& events
) {
    std::map<Decision, int> counts;

    for (const auto& event : events) {
        ++counts[event.decision];
    }

    std::cout << "\nSECURITY AUDIT REPORT\n";
    std::cout << "Total requests: " << events.size() << '\n';
    std::cout << "Allowed: " << counts[Decision::Allow] << '\n';
    std::cout << "Denied: " << counts[Decision::Deny] << '\n';
    std::cout << "Step-up: " << counts[Decision::StepUp] << '\n';

    for (const auto& event : events) {
        std::cout
            << event.identityId << " | "
            << event.resourceId << " | "
            << toString(event.action) << " | "
            << toString(event.decision) << " | "
            << event.reason << '\n';
    }
}

// ============================================================
// 11. Main application
// ============================================================

int main() {
    try {
        IdentityRegistry identities;
        DeviceRegistry devices;
        ResourceRegistry resources;
        PolicyDecisionPoint pdp;

        const auto now = Clock::now();

        identities.registerIdentity({
            "USR-001",
            "security.analyst",
            Role::SecurityAnalyst,
            "security",
            AuthLevel::PhishingResistant,
            true,
            true
        });

        identities.registerIdentity({
            "USR-002",
            "operations.employee",
            Role::Employee,
            "operations",
            AuthLevel::MFA,
            true,
            true
        });

        devices.registerDevice({
            "DEV-001",
            "USR-001",
            DeviceState::Compliant,
            true,
            now
        });

        devices.registerDevice({
            "DEV-002",
            "USR-002",
            DeviceState::Compliant,
            true,
            now
        });

        resources.add({
            "RES-001",
            "Security Intelligence Repository",
            "security",
            Sensitivity::Restricted
        });

        pdp.addPolicy({
            "POL-001",
            "RES-001",
            {
                Role::SecurityAnalyst,
                Role::Administrator
            },
            {
                Action::Read,
                Action::Execute
            },
            AuthLevel::MFA,
            true,
            true,
            40,
            15
        });

        PolicyEnforcementPoint pep(
            identities,
            devices,
            resources,
            pdp
        );

        AccessContext normalContext{
            "192.0.2.10",
            "Lucknow",
            10,
            true,
            false,
            false,
            Clock::now()
        };

        auto authorized = pep.requestAccess(
            "USR-001",
            "DEV-001",
            "RES-001",
            Action::Read,
            normalContext
        );

        require(
            authorized.decision == Decision::Allow,
            "Authorized analyst should receive access"
        );

        auto unauthorized = pep.requestAccess(
            "USR-002",
            "DEV-002",
            "RES-001",
            Action::Read,
            normalContext
        );

        require(
            unauthorized.decision == Decision::Deny,
            "Employee must not access restricted repository"
        );

        auto wrongAction = pep.requestAccess(
            "USR-001",
            "DEV-001",
            "RES-001",
            Action::Delete,
            normalContext
        );

        require(
            wrongAction.decision == Decision::Deny,
            "Delete must be denied"
        );

        AccessContext riskyContext{
            "198.51.100.10",
            "UNKNOWN",
            70,
            false,
            true,
            true,
            Clock::now()
        };

        auto risky = pep.requestAccess(
            "USR-001",
            "DEV-001",
            "RES-001",
            Action::Read,
            riskyContext
        );

        require(
            risky.decision == Decision::Deny,
            "High-risk request must be denied"
        );

        auto staleContext = normalContext;
        staleContext.requestedAt = now - Minutes(20);

        auto stale = pep.requestAccess(
            "USR-001",
            "DEV-001",
            "RES-001",
            Action::Read,
            staleContext
        );

        require(
            stale.decision == Decision::Deny,
            "Stale context must be denied"
        );

        require(
            devices.revoke("DEV-001"),
            "Device revocation should succeed"
        );

        auto revoked = pep.requestAccess(
            "USR-001",
            "DEV-001",
            "RES-001",
            Action::Read,
            normalContext
        );

        require(
            revoked.decision == Decision::Deny,
            "Revoked device must be denied"
        );

        require(
            identities.deactivate("USR-001"),
            "Identity deactivation should succeed"
        );

        auto inactive = pep.requestAccess(
            "USR-001",
            "DEV-001",
            "RES-001",
            Action::Read,
            normalContext
        );

        require(
            inactive.decision == Decision::Deny,
            "Inactive identity must be denied"
        );

        printReport(pep.getAuditEvents());

        std::cout << "\nAll C++17 security tests passed.\n";

        return 0;

    } catch (const std::exception& error) {
        std::cerr << "FATAL: " << error.what() << '\n';
        return 1;
    }
}
