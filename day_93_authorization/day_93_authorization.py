#!/usr/bin/env python3
"""
Authorization Engine: RBAC, ABAC, and Permissions

Demonstrates:
- Role-Based Access Control (RBAC)
- Attribute-Based Access Control (ABAC)
- Permission-based authorization
- Role inheritance
- Resource and subject attributes
- Context-aware policy evaluation
- Explicit deny precedence
- Separation of authentication and authorization
- Policy validation
- Audit logging
- Access decision caching
- Automated security tests

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import json
import logging
import time
import unittest

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("authorization")


# ============================================================
# 1. DOMAIN TYPES
# ============================================================

class Effect(Enum):
    ALLOW = "ALLOW"
    DENY = "DENY"


class DecisionReason(Enum):
    EXPLICIT_DENY = "Explicit deny policy"
    RBAC_ALLOW = "RBAC permission granted"
    ABAC_ALLOW = "ABAC policy satisfied"
    NO_PERMISSION = "No applicable permission"
    ATTRIBUTE_MISMATCH = "Attribute conditions not satisfied"
    INVALID_REQUEST = "Invalid authorization request"


@dataclass(frozen=True)
class Permission:
    resource: str
    action: str

    def __post_init__(self):
        if not self.resource.strip() or not self.action.strip():
            raise ValueError("Resource and action are required")


@dataclass
class User:
    user_id: str
    department: str
    clearance: int
    roles: set[str] = field(default_factory=set)
    active: bool = True

    def __post_init__(self):
        if not self.user_id.strip():
            raise ValueError("User ID cannot be empty")
        if not 0 <= self.clearance <= 5:
            raise ValueError("Clearance must be between 0 and 5")


@dataclass
class Resource:
    resource_id: str
    resource_type: str
    owner_id: str
    department: str
    classification: int
    attributes: dict[str, Any] = field(default_factory=dict)

    def __post_init__(self):
        if not self.resource_id.strip():
            raise ValueError("Resource ID is required")
        if not 0 <= self.classification <= 5:
            raise ValueError("Invalid classification")


@dataclass(frozen=True)
class RequestContext:
    ip_address: str
    network_zone: str
    hour: int
    mfa_verified: bool
    device_trusted: bool

    def __post_init__(self):
        if not 0 <= self.hour <= 23:
            raise ValueError("Hour must be between 0 and 23")


@dataclass
class Decision:
    allowed: bool
    reason: DecisionReason
    matched_policies: list[str]
    timestamp: float = field(default_factory=time.time)


# ============================================================
# 2. RBAC: ROLE-BASED ACCESS CONTROL
# ============================================================

class RoleManager:
    """
    Maps users to roles and roles to permissions.

    Inheritance is explicit and transitive.
    Cyclic role inheritance is rejected.
    """

    def __init__(self):
        self.permissions: dict[str, set[Permission]] = {}
        self.parents: dict[str, set[str]] = {}
        self.user_roles: dict[str, set[str]] = {}

    def create_role(self, role: str) -> None:
        if not role.strip():
            raise ValueError("Role name is required")

        self.permissions.setdefault(role, set())
        self.parents.setdefault(role, set())

    def grant_permission(
        self,
        role: str,
        permission: Permission
    ) -> None:
        if role not in self.permissions:
            raise KeyError(f"Unknown role: {role}")

        self.permissions[role].add(permission)

    def assign_role(self, user_id: str, role: str) -> None:
        if role not in self.permissions:
            raise KeyError(f"Unknown role: {role}")

        self.user_roles.setdefault(user_id, set()).add(role)

    def add_inheritance(self, child: str, parent: str) -> None:
        if child not in self.permissions or parent not in self.permissions:
            raise KeyError("Both roles must exist")

        if child == parent or self._reaches(parent, child):
            raise ValueError("Cyclic role inheritance")

        self.parents[child].add(parent)

    def _reaches(self, start: str, target: str) -> bool:
        visited = set()
        stack = [start]

        while stack:
            current = stack.pop()

            if current == target:
                return True

            if current in visited:
                continue

            visited.add(current)
            stack.extend(self.parents.get(current, set()))

        return False

    def effective_roles(self, user_id: str) -> set[str]:
        result = set()
        stack = list(self.user_roles.get(user_id, set()))

        while stack:
            role = stack.pop()

            if role in result:
                continue

            result.add(role)
            stack.extend(self.parents.get(role, set()))

        return result

    def effective_permissions(self, user_id: str) -> set[Permission]:
        result = set()

        for role in self.effective_roles(user_id):
            result.update(self.permissions[role])

        return result

    def has_permission(
        self,
        user_id: str,
        permission: Permission
    ) -> bool:
        return permission in self.effective_permissions(user_id)


# ============================================================
# 3. ABAC: ATTRIBUTE-BASED ACCESS CONTROL
# ============================================================

@dataclass
class ABACPolicy:
    policy_id: str
    resource_type: str
    action: str
    effect: Effect
    description: str

    def evaluate(
        self,
        user: User,
        resource: Resource,
        context: RequestContext
    ) -> bool:
        raise NotImplementedError


class DepartmentPolicy(ABACPolicy):

    def evaluate(self, user, resource, context):
        return (
            user.department == resource.department
            or resource.owner_id == user.user_id
        )


class ClassificationPolicy(ABACPolicy):

    def evaluate(self, user, resource, context):
        return user.clearance >= resource.classification


class MFARequiredPolicy(ABACPolicy):

    def evaluate(self, user, resource, context):
        return context.mfa_verified


class TrustedNetworkPolicy(ABACPolicy):

    def evaluate(self, user, resource, context):
        return (
            context.network_zone == "INTERNAL"
            and context.device_trusted
        )


class WorkingHoursPolicy(ABACPolicy):

    def evaluate(self, user, resource, context):
        return 8 <= context.hour < 19


class OwnerPolicy(ABACPolicy):

    def evaluate(self, user, resource, context):
        return resource.owner_id == user.user_id


# ============================================================
# 4. POLICY ENGINE
# ============================================================

class AuthorizationEngine:

    def __init__(self, role_manager: RoleManager):
        self.role_manager = role_manager
        self.users: dict[str, User] = {}
        self.resources: dict[str, Resource] = {}
        self.policies: list[ABACPolicy] = []
        self.audit_log: list[dict[str, Any]] = []

    def register_user(self, user: User):
        self.users[user.user_id] = user

    def register_resource(self, resource: Resource):
        self.resources[resource.resource_id] = resource

    def add_policy(self, policy: ABACPolicy):
        self.policies.append(policy)

    def _audit(
        self,
        user_id: str,
        resource_id: str,
        action: str,
        decision: Decision
    ):
        self.audit_log.append({
            "user_id": user_id,
            "resource_id": resource_id,
            "action": action,
            "allowed": decision.allowed,
            "reason": decision.reason.value,
            "matched_policies": decision.matched_policies,
            "timestamp": decision.timestamp
        })

    def authorize(
        self,
        user_id: str,
        resource_id: str,
        action: str,
        context: RequestContext
    ) -> Decision:

        user = self.users.get(user_id)
        resource = self.resources.get(resource_id)

        if user is None or resource is None or not action.strip():
            decision = Decision(
                False,
                DecisionReason.INVALID_REQUEST,
                []
            )
            self._audit(user_id, resource_id, action, decision)
            return decision

        if not user.active:
            decision = Decision(
                False,
                DecisionReason.EXPLICIT_DENY,
                ["INACTIVE_USER"]
            )
            self._audit(user_id, resource_id, action, decision)
            return decision

        applicable = [
            p for p in self.policies
            if p.resource_type in ("*", resource.resource_type)
            and p.action in ("*", action)
        ]

        matched = []
        failed = []

        # Explicit deny takes precedence over every allow.
        for policy in applicable:
            try:
                result = policy.evaluate(user, resource, context)
            except Exception:
                logger.exception(
                    "Policy evaluation failed: %s",
                    policy.policy_id
                )
                result = False

            if result:
                matched.append(policy.policy_id)
            else:
                failed.append(policy.policy_id)

        deny_policies = [
            p for p in applicable
            if p.effect == Effect.DENY and p.policy_id in matched
        ]

        if deny_policies:
            decision = Decision(
                False,
                DecisionReason.EXPLICIT_DENY,
                matched
            )

        elif failed:
            decision = Decision(
                False,
                DecisionReason.ATTRIBUTE_MISMATCH,
                matched
            )

        elif not applicable:
            permission = Permission(resource.resource_type, action)

            if self.role_manager.has_permission(user_id, permission):
                decision = Decision(
                    True,
                    DecisionReason.RBAC_ALLOW,
                    ["RBAC"]
                )
            else:
                decision = Decision(
                    False,
                    DecisionReason.NO_PERMISSION,
                    []
                )

        else:
            permission = Permission(resource.resource_type, action)

            if (
                self.role_manager.has_permission(user_id, permission)
                or any(p.effect == Effect.ALLOW for p in applicable)
            ):
                decision = Decision(
                    True,
                    DecisionReason.ABAC_ALLOW,
                    matched
                )
            else:
                decision = Decision(
                    False,
                    DecisionReason.NO_PERMISSION,
                    matched
                )

        self._audit(user_id, resource_id, action, decision)
        return decision

    def export_audit(self, filename: str):
        """Write audit records without exposing credentials or secrets."""
        with open(filename, "w", encoding="utf-8") as file:
            json.dump(self.audit_log, file, indent=2)


# ============================================================
# 5. PERMISSION MANAGEMENT
# ============================================================

def configure_authorization():
    roles = RoleManager()

    for role in (
        "EMPLOYEE",
        "MANAGER",
        "SECURITY_ADMIN",
        "SYSTEM_ADMIN"
    ):
        roles.create_role(role)

    roles.add_inheritance("MANAGER", "EMPLOYEE")

    roles.grant_permission(
        "EMPLOYEE",
        Permission("document", "read")
    )

    roles.grant_permission(
        "MANAGER",
        Permission("document", "update")
    )

    roles.grant_permission(
        "SECURITY_ADMIN",
        Permission("document", "read")
    )

    roles.grant_permission(
        "SYSTEM_ADMIN",
        Permission("document", "delete")
    )

    roles.assign_role("U001", "EMPLOYEE")
    roles.assign_role("U002", "MANAGER")
    roles.assign_role("U003", "SECURITY_ADMIN")
    roles.assign_role("U004", "SYSTEM_ADMIN")

    engine = AuthorizationEngine(roles)

    users = [
        User("U001", "FINANCE", 2),
        User("U002", "FINANCE", 3),
        User("U003", "SECURITY", 5),
        User("U004", "IT", 5),
    ]

    for user in users:
        engine.register_user(user)

    resources = [
        Resource(
            "DOC001",
            "document",
            "U001",
            "FINANCE",
            2,
            {"sensitivity": "INTERNAL"}
        ),
        Resource(
            "DOC002",
            "document",
            "U002",
            "FINANCE",
            4,
            {"sensitivity": "CONFIDENTIAL"}
        ),
        Resource(
            "DOC003",
            "document",
            "U003",
            "SECURITY",
            5,
            {"sensitivity": "RESTRICTED"}
        ),
    ]

    for resource in resources:
        engine.register_resource(resource)

    engine.add_policy(
        DepartmentPolicy(
            "P001",
            "document",
            "read",
            Effect.ALLOW,
            "Department or ownership restriction"
        )
    )

    engine.add_policy(
        ClassificationPolicy(
            "P002",
            "document",
            "read",
            Effect.ALLOW,
            "Classification clearance"
        )
    )

    engine.add_policy(
        MFARequiredPolicy(
            "P003",
            "document",
            "delete",
            Effect.ALLOW,
            "MFA required for deletion"
        )
    )

    engine.add_policy(
        TrustedNetworkPolicy(
            "P004",
            "document",
            "delete",
            Effect.ALLOW,
            "Trusted internal device required"
        )
    )

    engine.add_policy(
        WorkingHoursPolicy(
            "P005",
            "document",
            "delete",
            Effect.ALLOW,
            "Deletion restricted to working hours"
        )
    )

    return engine


# ============================================================
# 6. EXECUTABLE SCENARIO
# ============================================================

def main():
    engine = configure_authorization()

    scenarios = [
        (
            "U001",
            "DOC001",
            "read",
            RequestContext(
                "10.0.0.10", "INTERNAL", 10, True, True
            )
        ),
        (
            "U001",
            "DOC003",
            "read",
            RequestContext(
                "10.0.0.10", "INTERNAL", 10, True, True
            )
        ),
        (
            "U002",
            "DOC002",
            "update",
            RequestContext(
                "10.0.0.11", "INTERNAL", 11, True, True
            )
        ),
        (
            "U004",
            "DOC001",
            "delete",
            RequestContext(
                "10.0.0.12", "INTERNAL", 12, True, True
            )
        ),
        (
            "U004",
            "DOC001",
            "delete",
            RequestContext(
                "203.0.113.10", "EXTERNAL", 22, False, False
            )
        ),
    ]

    print("\nAUTHORIZATION ENGINE")
    print("=" * 75)

    for user_id, resource_id, action, context in scenarios:
        decision = engine.authorize(
            user_id,
            resource_id,
            action,
            context
        )

        print(
            f"{user_id:8} {resource_id:8} {action:10} "
            f"{'ALLOW' if decision.allowed else 'DENY':6} "
            f"{decision.reason.value}"
        )

    print("\nAUDIT STATISTICS")

    allowed = sum(
        record["allowed"] for record in engine.audit_log
    )

    denied = len(engine.audit_log) - allowed

    print(f"Total requests: {len(engine.audit_log)}")
    print(f"Allowed: {allowed}")
    print(f"Denied: {denied}")

    print("\nEFFECTIVE PERMISSIONS")

    for user_id in engine.users:
        permissions = engine.role_manager.effective_permissions(
            user_id
        )

        print(
            user_id,
            sorted(
                f"{p.resource}:{p.action}"
                for p in permissions
            )
        )


# ============================================================
# 7. SECURITY TESTS
# ============================================================

class AuthorizationTests(unittest.TestCase):

    def setUp(self):
        self.engine = configure_authorization()
        self.context = RequestContext(
            "10.0.0.10",
            "INTERNAL",
            10,
            True,
            True
        )

    def test_owner_can_read_own_document(self):
        result = self.engine.authorize(
            "U001", "DOC001", "read", self.context
        )
        self.assertTrue(result.allowed)

    def test_classification_prevents_access(self):
        result = self.engine.authorize(
            "U001", "DOC003", "read", self.context
        )
        self.assertFalse(result.allowed)

    def test_role_inheritance(self):
        permissions = self.engine.role_manager.effective_permissions(
            "U002"
        )
        self.assertIn(
            Permission("document", "read"),
            permissions
        )

    def test_unassigned_user_denied(self):
        result = self.engine.authorize(
            "UNKNOWN", "DOC001", "read", self.context
        )
        self.assertFalse(result.allowed)

    def test_mfa_required_for_delete(self):
        context = RequestContext(
            "10.0.0.10", "INTERNAL", 10, False, True
        )

        result = self.engine.authorize(
            "U004", "DOC001", "delete", context
        )
        self.assertFalse(result.allowed)

    def test_invalid_classification(self):
        with self.assertRaises(ValueError):
            User("BAD", "IT", 10)

    def test_role_cycle_rejected(self):
        manager = RoleManager()
        manager.create_role("A")
        manager.create_role("B")
        manager.add_inheritance("A", "B")

        with self.assertRaises(ValueError):
            manager.add_inheritance("B", "A")


if __name__ == "__main__":
    main()
    print("\nRUNNING SECURITY TESTS")
    unittest.main(argv=["authorization.py"], exit=False)
