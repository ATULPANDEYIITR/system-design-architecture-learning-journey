"use strict";

/*
 * Authorization Policy Engine
 *
 * RBAC: role and permission mapping.
 * ABAC: subject, resource, and environment attributes.
 * Permissions: resource-action capabilities.
 *
 * Node.js 18+
 * No external dependencies.
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

// ============================================================
// 1. CONSTANTS AND VALIDATION
// ============================================================

const Effect = Object.freeze({
    ALLOW: "ALLOW",
    DENY: "DENY"
});

const Decision = Object.freeze({
    ALLOW: "ALLOW",
    DENY: "DENY"
});

function requireString(value, name) {
    if (
        typeof value !== "string" ||
        value.trim().length === 0
    ) {
        throw new TypeError(`${name} must be a non-empty string`);
    }

    return value.trim();
}

function permissionKey(resource, action) {
    return `${resource}:${action}`;
}

function validateLevel(value, name) {
    if (!Number.isInteger(value) || value < 0 || value > 5) {
        throw new RangeError(`${name} must be between 0 and 5`);
    }
}

// ============================================================
// 2. IDENTITY AND RESOURCE OBJECTS
// ============================================================

class Subject {
    constructor({
        id,
        department,
        clearance,
        roles = [],
        active = true
    }) {
        this.id = requireString(id, "Subject ID");
        this.department = requireString(
            department,
            "Department"
        );

        validateLevel(clearance, "Clearance");

        if (!Array.isArray(roles)) {
            throw new TypeError("Roles must be an array");
        }

        this.clearance = clearance;
        this.roles = new Set(roles);
        this.active = Boolean(active);
    }
}

class ProtectedResource {
    constructor({
        id,
        type,
        ownerId,
        department,
        classification,
        attributes = {}
    }) {
        this.id = requireString(id, "Resource ID");
        this.type = requireString(type, "Resource type");
        this.ownerId = requireString(ownerId, "Owner ID");
        this.department = requireString(
            department,
            "Department"
        );

        validateLevel(classification, "Classification");

        this.classification = classification;
        this.attributes = Object.freeze({ ...attributes });
    }
}

// ============================================================
// 3. RBAC ROLE REGISTRY
// ============================================================

class RoleRegistry {
    #roles = new Map();
    #assignments = new Map();

    createRole(name) {
        name = requireString(name, "Role");

        if (this.#roles.has(name)) {
            throw new Error(`Role already exists: ${name}`);
        }

        this.#roles.set(name, {
            permissions: new Set(),
            parents: new Set()
        });
    }

    grant(role, resource, action) {
        const definition = this.#roles.get(role);

        if (!definition) {
            throw new Error(`Unknown role: ${role}`);
        }

        definition.permissions.add(
            permissionKey(resource, action)
        );
    }

    inherit(child, parent) {
        const childRole = this.#roles.get(child);
        const parentRole = this.#roles.get(parent);

        if (!childRole || !parentRole) {
            throw new Error("Both roles must exist");
        }

        if (child === parent || this.#reaches(parent, child)) {
            throw new Error("Role inheritance cycle detected");
        }

        childRole.parents.add(parent);
    }

    #reaches(start, target) {
        const visited = new Set();
        const stack = [start];

        while (stack.length > 0) {
            const current = stack.pop();

            if (current === target) return true;
            if (visited.has(current)) continue;

            visited.add(current);

            const role = this.#roles.get(current);

            if (role) {
                stack.push(...role.parents);
            }
        }

        return false;
    }

    assign(subject, role) {
        if (!this.#roles.has(role)) {
            throw new Error(`Unknown role: ${role}`);
        }

        if (!this.#assignments.has(subject.id)) {
            this.#assignments.set(subject.id, new Set());
        }

        this.#assignments.get(subject.id).add(role);
        subject.roles.add(role);
    }

    effectivePermissions(subject) {
        const permissions = new Set();
        const visited = new Set();

        const stack = [
            ...subject.roles,
            ...(this.#assignments.get(subject.id) || [])
        ];

        while (stack.length > 0) {
            const roleName = stack.pop();

            if (visited.has(roleName)) continue;
            visited.add(roleName);

            const role = this.#roles.get(roleName);

            if (!role) continue;

            for (const permission of role.permissions) {
                permissions.add(permission);
            }

            stack.push(...role.parents);
        }

        return permissions;
    }

    hasPermission(subject, resource, action) {
        return this.effectivePermissions(subject).has(
            permissionKey(resource, action)
        );
    }
}

// ============================================================
// 4. ABAC POLICY DEFINITIONS
// ============================================================

class Policy {
    constructor({
        id,
        resourceType,
        action,
        effect,
        condition
    }) {
        this.id = requireString(id, "Policy ID");
        this.resourceType = requireString(
            resourceType,
            "Resource type"
        );

        this.action = requireString(action, "Action");

        if (!Object.values(Effect).includes(effect)) {
            throw new Error("Invalid policy effect");
        }

        if (typeof condition !== "function") {
            throw new TypeError("Policy condition must be callable");
        }

        this.effect = effect;
        this.condition = condition;
    }

    applies(resource, action) {
        return (
            (this.resourceType === "*" ||
                this.resourceType === resource.type) &&
            (this.action === "*" || this.action === action)
        );
    }

    evaluate(subject, resource, context) {
        return Boolean(
            this.condition(subject, resource, context)
        );
    }
}

// ============================================================
// 5. AUTHORIZATION ENGINE
// ============================================================

class AuthorizationEngine extends EventEmitter {
    #subjects = new Map();
    #resources = new Map();
    #policies = [];
    #audit = [];
    #roles;

    constructor(roleRegistry) {
        super();

        this.#roles = roleRegistry;
    }

    registerSubject(subject) {
        if (!(subject instanceof Subject)) {
            throw new TypeError("Invalid subject");
        }

        this.#subjects.set(subject.id, subject);
    }

    registerResource(resource) {
        if (!(resource instanceof ProtectedResource)) {
            throw new TypeError("Invalid resource");
        }

        this.#resources.set(resource.id, resource);
    }

    addPolicy(policy) {
        if (!(policy instanceof Policy)) {
            throw new TypeError("Invalid policy");
        }

        if (this.#policies.some(p => p.id === policy.id)) {
            throw new Error("Duplicate policy ID");
        }

        this.#policies.push(policy);
    }

    #record(result) {
        const entry = Object.freeze({
            eventId: crypto.randomUUID(),
            timestamp: new Date().toISOString(),
            ...result
        });

        this.#audit.push(entry);

        this.emit("authorization", entry);

        return entry;
    }

    async authorize({
        subjectId,
        resourceId,
        action,
        context
    }) {
        try {
            subjectId = requireString(subjectId, "Subject ID");
            resourceId = requireString(resourceId, "Resource ID");
            action = requireString(action, "Action");

            if (!context || typeof context !== "object") {
                throw new TypeError("Request context is required");
            }

            if (
                !Number.isInteger(context.hour) ||
                context.hour < 0 ||
                context.hour > 23
            ) {
                throw new RangeError("Invalid request hour");
            }

            const subject = this.#subjects.get(subjectId);
            const resource = this.#resources.get(resourceId);

            if (!subject || !resource) {
                return this.#record({
                    subjectId,
                    resourceId,
                    action,
                    decision: Decision.DENY,
                    reason: "Unknown subject or resource"
                });
            }

            if (!subject.active) {
                return this.#record({
                    subjectId,
                    resourceId,
                    action,
                    decision: Decision.DENY,
                    reason: "Inactive subject"
                });
            }

            const applicable = this.#policies.filter(
                policy => policy.applies(resource, action)
            );

            // Evaluate policy conditions concurrently.
            // Each policy is isolated from the others.
            const evaluations = await Promise.all(
                applicable.map(async policy => {
                    try {
                        return {
                            policy,
                            matched: policy.evaluate(
                                subject,
                                resource,
                                context
                            )
                        };
                    } catch (error) {
                        return {
                            policy,
                            matched: false,
                            error: error.message
                        };
                    }
                })
            );

            const matched = evaluations.filter(
                item => item.matched
            );

            const failed = evaluations.filter(
                item => !item.matched
            );

            const explicitDeny = matched.find(
                item => item.policy.effect === Effect.DENY
            );

            let decision;
            let reason;

            if (explicitDeny) {
                decision = Decision.DENY;
                reason = `Explicit deny: ${explicitDeny.policy.id}`;
            } else if (failed.length > 0) {
                decision = Decision.DENY;
                reason = "ABAC policy condition failed";
            } else {
                const rbacAllowed = this.#roles.hasPermission(
                    subject,
                    resource.type,
                    action
                );

                const abacAllowed = matched.some(
                    item => item.policy.effect === Effect.ALLOW
                );

                if (rbacAllowed || abacAllowed) {
                    decision = Decision.ALLOW;
                    reason = rbacAllowed
                        ? "RBAC permission or combined policy satisfied"
                        : "ABAC policy satisfied";
                } else {
                    decision = Decision.DENY;
                    reason = "No matching permission or allow policy";
                }
            }

            return this.#record({
                subjectId,
                resourceId,
                action,
                decision,
                reason,
                matchedPolicies: matched.map(
                    item => item.policy.id
                ),
                failedPolicies: failed.map(
                    item => item.policy.id
                )
            });

        } catch (error) {
            return this.#record({
                subjectId: String(subjectId ?? ""),
                resourceId: String(resourceId ?? ""),
                action: String(action ?? ""),
                decision: Decision.DENY,
                reason: `Invalid request: ${error.message}`
            });
        }
    }

    getAuditReport() {
        return this.#audit.map(entry => ({ ...entry }));
    }

    getStatistics() {
        return this.#audit.reduce(
            (result, item) => {
                result.total++;

                if (item.decision === Decision.ALLOW) {
                    result.allowed++;
                } else {
                    result.denied++;
                }

                return result;
            },
            { total: 0, allowed: 0, denied: 0 }
        );
    }
}

// ============================================================
// 6. POLICY CONFIGURATION
// ============================================================

function configureSystem() {
    const roles = new RoleRegistry();

    ["EMPLOYEE", "MANAGER", "ADMIN", "SECURITY_ADMIN"]
        .forEach(role => roles.createRole(role));

    roles.inherit("MANAGER", "EMPLOYEE");

    roles.grant("EMPLOYEE", "document", "read");
    roles.grant("MANAGER", "document", "update");
    roles.grant("ADMIN", "document", "delete");
    roles.grant("SECURITY_ADMIN", "document", "read");

    const engine = new AuthorizationEngine(roles);

    const subjects = [
        new Subject({
            id: "U101",
            department: "FINANCE",
            clearance: 2
        }),
        new Subject({
            id: "U102",
            department: "FINANCE",
            clearance: 4
        }),
        new Subject({
            id: "U103",
            department: "SECURITY",
            clearance: 5
        }),
        new Subject({
            id: "U104",
            department: "IT",
            clearance: 5
        })
    ];

    roles.assign(subjects[0], "EMPLOYEE");
    roles.assign(subjects[1], "MANAGER");
    roles.assign(subjects[2], "SECURITY_ADMIN");
    roles.assign(subjects[3], "ADMIN");

    subjects.forEach(subject => engine.registerSubject(subject));

    const resources = [
        new ProtectedResource({
            id: "DOC101",
            type: "document",
            ownerId: "U101",
            department: "FINANCE",
            classification: 2
        }),
        new ProtectedResource({
            id: "DOC102",
            type: "document",
            ownerId: "U102",
            department: "FINANCE",
            classification: 4
        }),
        new ProtectedResource({
            id: "DOC103",
            type: "document",
            ownerId: "U103",
            department: "SECURITY",
            classification: 5
        })
    ];

    resources.forEach(resource => engine.registerResource(resource));

    engine.addPolicy(new Policy({
        id: "P_DEPARTMENT",
        resourceType: "document",
        action: "read",
        effect: Effect.ALLOW,
        condition: (s, r) =>
            s.department === r.department ||
            s.id === r.ownerId
    }));

    engine.addPolicy(new Policy({
        id: "P_CLEARANCE",
        resourceType: "document",
        action: "read",
        effect: Effect.ALLOW,
        condition: (s, r) =>
            s.clearance >= r.classification
    }));

    engine.addPolicy(new Policy({
        id: "P_DELETE_MFA",
        resourceType: "document",
        action: "delete",
        effect: Effect.ALLOW,
        condition: (s, r, c) =>
            c.mfaVerified === true
    }));

    engine.addPolicy(new Policy({
        id: "P_DELETE_NETWORK",
        resourceType: "document",
        action: "delete",
        effect: Effect.ALLOW,
        condition: (s, r, c) =>
            c.networkZone === "INTERNAL" &&
            c.deviceTrusted === true
    }));

    engine.addPolicy(new Policy({
        id: "P_DELETE_HOURS",
        resourceType: "document",
        action: "delete",
        effect: Effect.ALLOW,
        condition: (s, r, c) =>
            c.hour >= 8 && c.hour < 19
    }));

    return engine;
}

// ============================================================
// 7. EVENT-DRIVEN EXECUTION
// ============================================================

async function main() {
    const engine = configureSystem();

    engine.on("authorization", event => {
        console.log(
            `[AUDIT] ${event.subjectId} -> ${event.resourceId}: ` +
            `${event.decision} (${event.reason})`
        );
    });

    const requests = [
        {
            subjectId: "U101",
            resourceId: "DOC101",
            action: "read",
            context: {
                hour: 10,
                networkZone: "INTERNAL",
                mfaVerified: true,
                deviceTrusted: true
            }
        },
        {
            subjectId: "U101",
            resourceId: "DOC103",
            action: "read",
            context: {
                hour: 10,
                networkZone: "INTERNAL",
                mfaVerified: true,
                deviceTrusted: true
            }
        },
        {
            subjectId: "U104",
            resourceId: "DOC101",
            action: "delete",
            context: {
                hour: 10,
                networkZone: "INTERNAL",
                mfaVerified: true,
                deviceTrusted: true
            }
        },
        {
            subjectId: "U104",
            resourceId: "DOC101",
            action: "delete",
            context: {
                hour: 22,
                networkZone: "EXTERNAL",
                mfaVerified: false,
                deviceTrusted: false
            }
        }
    ];

    console.log("\nAUTHORIZATION RESULTS\n");

    const results = await Promise.all(
        requests.map(request => engine.authorize(request))
    );

    console.table(
        results.map(result => ({
            subject: result.subjectId,
            resource: result.resourceId,
            action: result.action,
            decision: result.decision,
            reason: result.reason
        }))
    );

    console.log("\nSTATISTICS");
    console.log(engine.getStatistics());

    console.log("\nAUDIT RECORD COUNT");
    console.log(engine.getAuditReport().length);
}

main().catch(error => {
    console.error("Authorization service failure:", error);
    process.exitCode = 1;
});
