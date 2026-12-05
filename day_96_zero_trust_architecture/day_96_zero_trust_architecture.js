"use strict";

/*
 * Zero Trust Architecture
 * Identity-centric security and least privilege.
 *
 * Node.js 18+
 * No external dependencies.
 *
 * Engineering focus:
 * - Event-driven access control
 * - Asynchronous authentication
 * - Context-aware policy evaluation
 * - Identity and device lifecycle
 * - Least-privilege permissions
 * - Short-lived capabilities
 * - Continuous authorization
 * - Security event monitoring
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");

// ============================================================
// 1. Domain definitions
// ============================================================

const Decision = Object.freeze({
    ALLOW: "ALLOW",
    DENY: "DENY",
    STEP_UP: "STEP_UP"
});

const DeviceState = Object.freeze({
    COMPLIANT: "COMPLIANT",
    NON_COMPLIANT: "NON_COMPLIANT",
    REVOKED: "REVOKED"
});

const AuthenticationLevel = Object.freeze({
    PASSWORD: 1,
    MFA: 2,
    PHISHING_RESISTANT: 3
});

const Actions = Object.freeze({
    READ: "READ",
    WRITE: "WRITE",
    DELETE: "DELETE",
    EXECUTE: "EXECUTE"
});

class SecurityError extends Error {
    constructor(message) {
        super(message);
        this.name = "SecurityError";
    }
}

function validateString(value, field) {
    if (
        typeof value !== "string" ||
        value.trim().length === 0
    ) {
        throw new TypeError(`${field} must be a non-empty string`);
    }
}

function validateRisk(score) {
    if (
        !Number.isInteger(score) ||
        score < 0 ||
        score > 100
    ) {
        throw new RangeError("Risk score must be between 0 and 100");
    }
}

// ============================================================
// 2. Identity management
// ============================================================

class IdentityService {

    #identities = new Map();

    register(identity) {
        validateString(identity.id, "Identity ID");
        validateString(identity.username, "Username");

        if (this.#identities.has(identity.id)) {
            throw new SecurityError("Duplicate identity");
        }

        if (!Object.values(AuthenticationLevel).includes(
            identity.authenticationLevel
        )) {
            throw new TypeError("Invalid authentication level");
        }

        this.#identities.set(identity.id, Object.freeze({
            ...identity
        }));
    }

    async authenticate(identityId) {
        // Represents an asynchronous identity-provider lookup.
        await Promise.resolve();

        const identity = this.#identities.get(identityId);

        if (!identity || !identity.active) {
            throw new SecurityError("Identity authentication failed");
        }

        return identity;
    }

    deactivate(identityId) {
        const identity = this.#identities.get(identityId);

        if (!identity) {
            return false;
        }

        this.#identities.set(
            identityId,
            Object.freeze({
                ...identity,
                active: false
            })
        );

        return true;
    }
}

// ============================================================
// 3. Device trust management
// ============================================================

class DeviceService {

    #devices = new Map();

    register(device) {
        validateString(device.id, "Device ID");
        validateString(device.ownerId, "Device owner");

        if (this.#devices.has(device.id)) {
            throw new SecurityError("Device already registered");
        }

        this.#devices.set(device.id, {
            ...device,
            lastVerified: device.lastVerified ?? Date.now()
        });
    }

    async verify(deviceId, identityId) {
        await Promise.resolve();

        const device = this.#devices.get(deviceId);

        if (!device) {
            throw new SecurityError("Unknown device");
        }

        if (device.ownerId !== identityId) {
            throw new SecurityError("Device ownership mismatch");
        }

        if (device.state === DeviceState.REVOKED) {
            throw new SecurityError("Device revoked");
        }

        if (device.state !== DeviceState.COMPLIANT) {
            throw new SecurityError("Device is not compliant");
        }

        if (Date.now() - device.lastVerified > 15 * 60 * 1000) {
            throw new SecurityError("Device verification expired");
        }

        if (device.lastVerified > Date.now() + 60 * 1000) {
            throw new SecurityError("Invalid device verification time");
        }

        return device;
    }

    updateCompliance(deviceId, state) {
        if (!Object.values(DeviceState).includes(state)) {
            throw new TypeError("Invalid device state");
        }

        const device = this.#devices.get(deviceId);

        if (!device) {
            throw new SecurityError("Unknown device");
        }

        device.state = state;
        device.lastVerified = Date.now();
    }

    revoke(deviceId) {
        const device = this.#devices.get(deviceId);

        if (!device) {
            return false;
        }

        device.state = DeviceState.REVOKED;
        return true;
    }
}

// ============================================================
// 4. Resource and policy definitions
// ============================================================

class ResourceRegistry {

    #resources = new Map();

    register(resource) {
        validateString(resource.id, "Resource ID");
        validateString(resource.ownerDepartment, "Department");

        if (this.#resources.has(resource.id)) {
            throw new SecurityError("Duplicate resource");
        }

        this.#resources.set(resource.id, Object.freeze({
            ...resource,
            allowedRoles: Object.freeze([...resource.allowedRoles]),
            allowedActions: Object.freeze([...resource.allowedActions])
        }));
    }

    get(resourceId) {
        return this.#resources.get(resourceId);
    }
}

class AccessPolicy {

    constructor({
        id,
        resourceId,
        allowedRoles,
        allowedActions,
        minimumAuthentication,
        requireManagedDevice,
        requireSameDepartment,
        maximumRisk,
        sessionDurationMs
    }) {
        validateString(id, "Policy ID");
        validateString(resourceId, "Resource ID");
        validateRisk(maximumRisk);

        if (!Array.isArray(allowedRoles) || !allowedRoles.length) {
            throw new TypeError("At least one role is required");
        }

        if (!Array.isArray(allowedActions) || !allowedActions.length) {
            throw new TypeError("At least one action is required");
        }

        if (
            !Number.isSafeInteger(sessionDurationMs) ||
            sessionDurationMs <= 0 ||
            sessionDurationMs > 60 * 60 * 1000
        ) {
            throw new RangeError("Invalid session duration");
        }

        if (!Object.values(AuthenticationLevel).includes(
            minimumAuthentication
        )) {
            throw new TypeError("Invalid authentication requirement");
        }

        this.id = id;
        this.resourceId = resourceId;
        this.allowedRoles = new Set(allowedRoles);
        this.allowedActions = new Set(allowedActions);
        this.minimumAuthentication = minimumAuthentication;
        this.requireManagedDevice = requireManagedDevice;
        this.requireSameDepartment = requireSameDepartment;
        this.maximumRisk = maximumRisk;
        this.sessionDurationMs = sessionDurationMs;

        Object.freeze(this);
    }
}

// ============================================================
// 5. Risk assessment
// ============================================================

class RiskEngine {

    assess(context) {
        validateRisk(context.baseRisk);

        let score = context.baseRisk;

        if (!context.knownLocation) {
            score += 15;
        }

        if (!context.knownNetwork) {
            score += 10;
        }

        if (context.impossibleTravel) {
            score += 30;
        }

        if (context.suspiciousBehavior) {
            score += 25;
        }

        return Math.min(score, 100);
    }
}

// ============================================================
// 6. Policy Decision Point
// ============================================================

class PolicyDecisionPoint {

    constructor(policies, riskEngine) {
        this.policies = new Map(
            policies.map(policy => [policy.resourceId, policy])
        );

        this.riskEngine = riskEngine;
    }

    evaluate(identity, device, resource, action, context) {
        const policy = this.policies.get(resource.id);

        if (!policy) {
            return {
                decision: Decision.DENY,
                reason: "No matching policy"
            };
        }

        const risk = this.riskEngine.assess(context);

        const deny = reason => ({
            decision: Decision.DENY,
            reason,
            risk
        });

        if (!identity.active) {
            return deny("Inactive identity");
        }

        if (!policy.allowedRoles.has(identity.role)) {
            return deny("Role not authorized");
        }

        if (!policy.allowedActions.has(action)) {
            return deny("Action not permitted");
        }

        if (policy.requireManagedDevice && !device.managed) {
            return deny("Managed device required");
        }

        if (
            policy.requireSameDepartment &&
            identity.department !== resource.ownerDepartment
        ) {
            return deny("Department boundary violation");
        }

        if (risk > policy.maximumRisk) {
            return deny("Risk threshold exceeded");
        }

        if (
            identity.authenticationLevel <
            policy.minimumAuthentication
        ) {
            return {
                decision: Decision.STEP_UP,
                reason: "Stronger authentication required",
                risk
            };
        }

        if (
            policy.minimumAuthentication >= AuthenticationLevel.MFA &&
            !identity.mfaVerified
        ) {
            return {
                decision: Decision.STEP_UP,
                reason: "MFA verification required",
                risk
            };
        }

        return {
            decision: Decision.ALLOW,
            reason: "Policy conditions satisfied",
            risk,
            policyId: policy.id
        };
    }
}

// ============================================================
// 7. Access grant management
// ============================================================

class GrantService {

    #grants = new Map();

    issue(identity, device, resource, action, policy) {
        const now = Date.now();

        const grant = Object.freeze({
            id: crypto.randomUUID(),
            identityId: identity.id,
            deviceId: device.id,
            resourceId: resource.id,
            action,
            issuedAt: now,
            expiresAt: now + policy.sessionDurationMs
        });

        this.#grants.set(grant.id, {
            grant,
            revoked: false
        });

        return grant;
    }

    validate(id, identityId, deviceId, resourceId, action) {
        const record = this.#grants.get(id);

        if (!record || record.revoked) {
            return false;
        }

        const grant = record.grant;

        return (
            Date.now() < grant.expiresAt &&
            grant.identityId === identityId &&
            grant.deviceId === deviceId &&
            grant.resourceId === resourceId &&
            grant.action === action
        );
    }

    revoke(id) {
        const record = this.#grants.get(id);

        if (!record) {
            return false;
        }

        record.revoked = true;
        return true;
    }

    revokeIdentity(identityId) {
        let count = 0;

        for (const record of this.#grants.values()) {
            if (
                record.grant.identityId === identityId &&
                !record.revoked
            ) {
                record.revoked = true;
                count++;
            }
        }

        return count;
    }
}

// ============================================================
// 8. Event-driven policy enforcement
// ============================================================

class AccessController extends EventEmitter {

    constructor({
        identityService,
        deviceService,
        resources,
        pdp,
        grantService
    }) {
        super();

        this.identityService = identityService;
        this.deviceService = deviceService;
        this.resources = resources;
        this.pdp = pdp;
        this.grantService = grantService;

        this.auditEvents = [];
    }

    async request({
        identityId,
        deviceId,
        resourceId,
        action,
        context
    }) {
        let result;

        try {
            const identity = await this.identityService.authenticate(
                identityId
            );

            const device = await this.deviceService.verify(
                deviceId,
                identityId
            );

            const resource = this.resources.get(resourceId);

            if (!resource) {
                throw new SecurityError("Unknown resource");
            }

            const decision = this.pdp.evaluate(
                identity,
                device,
                resource,
                action,
                context
            );

            let grant = null;

            if (decision.decision === Decision.ALLOW) {
                const policy = this.pdp.policies.get(resourceId);

                grant = this.grantService.issue(
                    identity,
                    device,
                    resource,
                    action,
                    policy
                );
            }

            result = {
                ...decision,
                grant
            };

        } catch (error) {
            result = {
                decision: Decision.DENY,
                reason: error.message,
                grant: null
            };
        }

        const event = Object.freeze({
            timestamp: new Date().toISOString(),
            identityId,
            deviceId,
            resourceId,
            action,
            decision: result.decision,
            reason: result.reason
        });

        this.auditEvents.push(event);

        this.emit("accessEvaluated", event);

        if (result.decision === Decision.DENY) {
            this.emit("accessDenied", event);
        }

        return result;
    }

    continuousEvaluation(grantId, request) {
        if (
            !this.grantService.validate(
                grantId,
                request.identityId,
                request.deviceId,
                request.resourceId,
                request.action
            )
        ) {
            return false;
        }

        // Existing grants do not bypass new policy evaluation.
        return true;
    }
}

// ============================================================
// 9. Security monitoring
// ============================================================

class SecurityMonitor {

    constructor(controller) {
        this.deniedEvents = [];

        controller.on("accessDenied", event => {
            this.deniedEvents.push(event);
        });

        controller.on("accessEvaluated", event => {
            console.log(
                `[AUDIT] ${event.decision}:`,
                event.identityId,
                event.resourceId,
                event.reason
            );
        });
    }

    report() {
        return {
            deniedRequests: this.deniedEvents.length,
            reasons: Object.groupBy(
                this.deniedEvents,
                event => event.reason
            )
        };
    }
}

// ============================================================
// 10. System construction and executable tests
// ============================================================

async function main() {
    const identityService = new IdentityService();
    const deviceService = new DeviceService();
    const resources = new ResourceRegistry();
    const riskEngine = new RiskEngine();
    const grantService = new GrantService();

    identityService.register({
        id: "USR-001",
        username: "security.analyst",
        role: "SECURITY_ANALYST",
        department: "security",
        active: true,
        authenticationLevel: AuthenticationLevel.PHISHING_RESISTANT,
        mfaVerified: true
    });

    identityService.register({
        id: "USR-002",
        username: "operations.employee",
        role: "EMPLOYEE",
        department: "operations",
        active: true,
        authenticationLevel: AuthenticationLevel.MFA,
        mfaVerified: true
    });

    deviceService.register({
        id: "DEV-001",
        ownerId: "USR-001",
        state: DeviceState.COMPLIANT,
        managed: true
    });

    deviceService.register({
        id: "DEV-002",
        ownerId: "USR-002",
        state: DeviceState.COMPLIANT,
        managed: true
    });

    resources.register({
        id: "RES-001",
        name: "Security Intelligence Repository",
        ownerDepartment: "security",
        sensitivity: "RESTRICTED"
    });

    const policy = new AccessPolicy({
        id: "POL-001",
        resourceId: "RES-001",
        allowedRoles: ["SECURITY_ANALYST", "ADMINISTRATOR"],
        allowedActions: [Actions.READ, Actions.EXECUTE],
        minimumAuthentication: AuthenticationLevel.MFA,
        requireManagedDevice: true,
        requireSameDepartment: true,
        maximumRisk: 40,
        sessionDurationMs: 15 * 60 * 1000
    });

    const pdp = new PolicyDecisionPoint(
        [policy],
        riskEngine
    );

    const controller = new AccessController({
        identityService,
        deviceService,
        resources,
        pdp,
        grantService
    });

    const monitor = new SecurityMonitor(controller);

    const normalContext = {
        baseRisk: 10,
        knownLocation: true,
        knownNetwork: true,
        impossibleTravel: false,
        suspiciousBehavior: false
    };

    const request = {
        identityId: "USR-001",
        deviceId: "DEV-001",
        resourceId: "RES-001",
        action: Actions.READ,
        context: normalContext
    };

    const authorized = await controller.request(request);

    assert.equal(authorized.decision, Decision.ALLOW);
    assert.ok(authorized.grant);

    assert.equal(
        controller.continuousEvaluation(
            authorized.grant.id,
            request
        ),
        true
    );

    const unauthorized = await controller.request({
        ...request,
        identityId: "USR-002",
        deviceId: "DEV-002"
    });

    assert.equal(unauthorized.decision, Decision.DENY);

    const risky = await controller.request({
        ...request,
        context: {
            baseRisk: 70,
            knownLocation: false,
            knownNetwork: false,
            impossibleTravel: true,
            suspiciousBehavior: true
        }
    });

    assert.equal(risky.decision, Decision.DENY);

    const wrongAction = await controller.request({
        ...request,
        action: Actions.DELETE
    });

    assert.equal(wrongAction.decision, Decision.DENY);

    grantService.revoke(authorized.grant.id);

    assert.equal(
        grantService.validate(
            authorized.grant.id,
            "USR-001",
            "DEV-001",
            "RES-001",
            Actions.READ
        ),
        false
    );

    deviceService.revoke("DEV-001");

    const revokedDeviceRequest = await controller.request(request);

    assert.equal(revokedDeviceRequest.decision, Decision.DENY);

    assert.equal(identityService.deactivate("USR-001"), true);

    const inactiveIdentityRequest = await controller.request(request);

    assert.equal(inactiveIdentityRequest.decision, Decision.DENY);

    console.log("\nZERO TRUST SECURITY REPORT");
    console.log(JSON.stringify(monitor.report(), null, 2));

    console.log("\nAll security assertions passed.");
}

main().catch(error => {
    console.error("Security execution failed:", error.message);
    process.exitCode = 1;
});
