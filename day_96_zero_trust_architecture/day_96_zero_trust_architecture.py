#!/usr/bin/env python3
"""
Zero Trust Architecture: Identity-Centric Security and Least Privilege.

Implements:
- Identity and device verification
- Authentication strength and MFA
- Resource-specific authorization
- Least-privilege access policies
- Context-aware risk evaluation
- Policy Decision Point (PDP)
- Policy Enforcement Point (PEP)
- Continuous access evaluation
- Short-lived access grants
- Session revocation
- Audit logging and security testing

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import logging
import secrets
import unittest

from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from enum import Enum
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("zero_trust")


# ============================================================
# 1. Domain types
# ============================================================

class Role(str, Enum):
    EMPLOYEE = "employee"
    SECURITY_ANALYST = "security_analyst"
    ADMINISTRATOR = "administrator"
    SERVICE_ACCOUNT = "service_account"


class AuthenticationLevel(int, Enum):
    PASSWORD = 1
    MFA = 2
    PHISHING_RESISTANT = 3


class DeviceState(str, Enum):
    COMPLIANT = "compliant"
    NON_COMPLIANT = "non_compliant"
    UNKNOWN = "unknown"
    REVOKED = "revoked"


class Decision(str, Enum):
    ALLOW = "allow"
    DENY = "deny"
    STEP_UP = "step_up"


class ResourceSensitivity(int, Enum):
    PUBLIC = 1
    INTERNAL = 2
    CONFIDENTIAL = 3
    RESTRICTED = 4


class Action(str, Enum):
    READ = "read"
    WRITE = "write"
    DELETE = "delete"
    EXECUTE = "execute"


@dataclass(frozen=True)
class Identity:
    identity_id: str
    username: str
    role: Role
    active: bool = True
    department: str = "general"
    authentication_level: AuthenticationLevel = (
        AuthenticationLevel.PASSWORD
    )
    mfa_verified: bool = False


@dataclass
class Device:
    device_id: str
    owner_id: str
    state: DeviceState
    managed: bool
    last_verified: datetime
    revoked: bool = False


@dataclass(frozen=True)
class Resource:
    resource_id: str
    name: str
    sensitivity: ResourceSensitivity
    owner_department: str


@dataclass(frozen=True)
class AccessContext:
    source_ip: str
    location: str
    risk_score: int
    requested_at: datetime
    network_trusted: bool = False


@dataclass(frozen=True)
class AccessPolicy:
    policy_id: str
    resource_id: str
    allowed_roles: frozenset[Role]
    allowed_actions: frozenset[Action]
    minimum_authentication: AuthenticationLevel
    require_compliant_device: bool
    require_managed_device: bool
    maximum_risk: int
    maximum_session_minutes: int
    require_same_department: bool = False


@dataclass
class AccessDecision:
    decision: Decision
    reason: str
    evaluated_at: datetime
    policy_id: Optional[str] = None


@dataclass
class AccessGrant:
    grant_id: str
    identity_id: str
    device_id: str
    resource_id: str
    action: Action
    issued_at: datetime
    expires_at: datetime
    revoked: bool = False


@dataclass
class AuditEvent:
    timestamp: datetime
    identity_id: str
    resource_id: str
    action: str
    decision: str
    reason: str
    device_id: str


# ============================================================
# 2. Identity and device registries
# ============================================================

class IdentityRegistry:

    def __init__(self):
        self.identities: dict[str, Identity] = {}

    def register(self, identity: Identity) -> None:
        if identity.identity_id in self.identities:
            raise ValueError("Identity already registered.")

        if not identity.username.strip():
            raise ValueError("Username cannot be empty.")

        self.identities[identity.identity_id] = identity

    def authenticate(self, identity_id: str) -> Identity:
        identity = self.identities.get(identity_id)

        if identity is None:
            raise PermissionError("Unknown identity.")

        if not identity.active:
            raise PermissionError("Identity is disabled.")

        return identity


class DeviceRegistry:

    MAX_VERIFICATION_AGE = timedelta(minutes=15)

    def __init__(self):
        self.devices: dict[str, Device] = {}

    def register(self, device: Device) -> None:
        if device.device_id in self.devices:
            raise ValueError("Device already registered.")

        self.devices[device.device_id] = device

    def verify(self, device_id: str, identity_id: str) -> Device:
        device = self.devices.get(device_id)

        if device is None:
            raise PermissionError("Unknown device.")

        if device.owner_id != identity_id:
            raise PermissionError("Device ownership mismatch.")

        if device.revoked or device.state == DeviceState.REVOKED:
            raise PermissionError("Device has been revoked.")

        if device.state != DeviceState.COMPLIANT:
            raise PermissionError("Device is not compliant.")

        age = datetime.now(timezone.utc) - device.last_verified

        if age < timedelta(0) or age > self.MAX_VERIFICATION_AGE:
            raise PermissionError("Device verification is stale.")

        return device


# ============================================================
# 3. Policy Decision Point
# ============================================================

class PolicyDecisionPoint:

    def __init__(self, policies: list[AccessPolicy]):
        self.policies = {
            policy.policy_id: policy
            for policy in policies
        }

    def evaluate(
        self,
        identity: Identity,
        device: Device,
        resource: Resource,
        action: Action,
        context: AccessContext
    ) -> AccessDecision:

        now = datetime.now(timezone.utc)

        policy = next(
            (
                p for p in self.policies.values()
                if p.resource_id == resource.resource_id
            ),
            None
        )

        if policy is None:
            return AccessDecision(
                Decision.DENY,
                "No applicable access policy.",
                now
            )

        def deny(reason: str) -> AccessDecision:
            return AccessDecision(
                Decision.DENY,
                reason,
                now,
                policy.policy_id
            )

        if not identity.active:
            return deny("Identity inactive.")

        if device.owner_id != identity.identity_id:
            return deny("Device ownership mismatch.")

        if device.revoked or device.state == DeviceState.REVOKED:
            return deny("Device revoked.")

        if device.state != DeviceState.COMPLIANT:
            return deny("Device compliance requirement failed.")

        if (
            context.requested_at.tzinfo is None
            or context.requested_at.utcoffset() is None
        ):
            return deny("Request timestamp must be timezone-aware.")

        if (
            context.requested_at > now + timedelta(minutes=1)
            or now - context.requested_at > timedelta(minutes=5)
        ):
            return deny("Request context is stale.")

        if not 0 <= context.risk_score <= 100:
            return deny("Invalid risk score.")

        if identity.role not in policy.allowed_roles:
            return deny("Role is not authorized.")

        if action not in policy.allowed_actions:
            return deny("Action is not permitted.")

        if policy.require_same_department:
            if identity.department != resource.owner_department:
                return deny("Department boundary violation.")

        if policy.require_managed_device and not device.managed:
            return deny("Managed device required.")

        if policy.require_compliant_device:
            if device.state != DeviceState.COMPLIANT:
                return deny("Compliant device required.")

        if context.risk_score > policy.maximum_risk:
            return deny("Risk threshold exceeded.")

        if identity.authentication_level.value < (
            policy.minimum_authentication.value
        ):
            return AccessDecision(
                Decision.STEP_UP,
                "Stronger authentication required.",
                now,
                policy.policy_id
            )

        if (
            policy.minimum_authentication.value
            >= AuthenticationLevel.MFA.value
            and not identity.mfa_verified
        ):
            return AccessDecision(
                Decision.STEP_UP,
                "MFA verification required.",
                now,
                policy.policy_id
            )

        return AccessDecision(
            Decision.ALLOW,
            "All applicable security conditions satisfied.",
            now,
            policy.policy_id
        )


# ============================================================
# 4. Policy Enforcement Point
# ============================================================

class PolicyEnforcementPoint:

    def __init__(
        self,
        pdp: PolicyDecisionPoint,
        identities: IdentityRegistry,
        devices: DeviceRegistry
    ):
        self.pdp = pdp
        self.identities = identities
        self.devices = devices
        self.resources: dict[str, Resource] = {}
        self.grants: dict[str, AccessGrant] = {}
        self.audit_log: list[AuditEvent] = []

    def register_resource(self, resource: Resource) -> None:
        if resource.resource_id in self.resources:
            raise ValueError("Resource already registered.")

        self.resources[resource.resource_id] = resource

    def record(
        self,
        identity_id: str,
        resource_id: str,
        action: Action,
        device_id: str,
        decision: AccessDecision
    ) -> None:

        self.audit_log.append(
            AuditEvent(
                timestamp=datetime.now(timezone.utc),
                identity_id=identity_id,
                resource_id=resource_id,
                action=action.value,
                decision=decision.decision.value,
                reason=decision.reason,
                device_id=device_id
            )
        )

    def request_access(
        self,
        identity_id: str,
        device_id: str,
        resource_id: str,
        action: Action,
        context: AccessContext
    ) -> AccessDecision:

        try:
            identity = self.identities.authenticate(identity_id)
            device = self.devices.verify(device_id, identity_id)

            resource = self.resources.get(resource_id)

            if resource is None:
                raise PermissionError("Unknown resource.")

            decision = self.pdp.evaluate(
                identity,
                device,
                resource,
                action,
                context
            )

            if decision.decision == Decision.ALLOW:

                policy = self.pdp.policies[decision.policy_id]

                # Grants are scoped to one identity, device,
                # resource and action.
                grant = AccessGrant(
                    grant_id=secrets.token_urlsafe(24),
                    identity_id=identity_id,
                    device_id=device_id,
                    resource_id=resource_id,
                    action=action,
                    issued_at=datetime.now(timezone.utc),
                    expires_at=(
                        datetime.now(timezone.utc)
                        + timedelta(
                            minutes=policy.maximum_session_minutes
                        )
                    )
                )

                self.grants[grant.grant_id] = grant

            self.record(
                identity_id,
                resource_id,
                action,
                device_id,
                decision
            )

            return decision

        except PermissionError as exc:
            decision = AccessDecision(
                Decision.DENY,
                str(exc),
                datetime.now(timezone.utc)
            )

            self.record(
                identity_id,
                resource_id,
                action,
                device_id,
                decision
            )

            return decision

    def validate_grant(
        self,
        grant_id: str,
        identity_id: str,
        device_id: str,
        resource_id: str,
        action: Action
    ) -> bool:

        grant = self.grants.get(grant_id)

        if grant is None or grant.revoked:
            return False

        now = datetime.now(timezone.utc)

        return (
            now < grant.expires_at
            and grant.identity_id == identity_id
            and grant.device_id == device_id
            and grant.resource_id == resource_id
            and grant.action == action
        )

    def revoke_grant(self, grant_id: str) -> bool:
        grant = self.grants.get(grant_id)

        if grant is None:
            return False

        grant.revoked = True
        return True

    def revoke_identity_sessions(self, identity_id: str) -> int:
        count = 0

        for grant in self.grants.values():
            if grant.identity_id == identity_id and not grant.revoked:
                grant.revoked = True
                count += 1

        return count


# ============================================================
# 5. Security event analysis
# ============================================================

class SecurityMonitor:

    @staticmethod
    def summarize(events: list[AuditEvent]) -> dict:
        result = {
            "total_requests": len(events),
            "allowed": 0,
            "denied": 0,
            "step_up": 0,
            "denial_reasons": {}
        }

        for event in events:
            if event.decision in result:
                result[event.decision] += 1

            if event.decision == Decision.DENY.value:
                result["denial_reasons"][event.reason] = (
                    result["denial_reasons"].get(event.reason, 0) + 1
                )

        return result


# ============================================================
# 6. Configuration and execution
# ============================================================

def build_system():
    identities = IdentityRegistry()
    devices = DeviceRegistry()

    now = datetime.now(timezone.utc)

    identities.register(
        Identity(
            identity_id="USR-1001",
            username="security.analyst",
            role=Role.SECURITY_ANALYST,
            department="security",
            authentication_level=AuthenticationLevel.PHISHING_RESISTANT,
            mfa_verified=True
        )
    )

    identities.register(
        Identity(
            identity_id="USR-1002",
            username="ordinary.employee",
            role=Role.EMPLOYEE,
            department="operations",
            authentication_level=AuthenticationLevel.MFA,
            mfa_verified=True
        )
    )

    devices.register(
        Device(
            device_id="DEV-1001",
            owner_id="USR-1001",
            state=DeviceState.COMPLIANT,
            managed=True,
            last_verified=now
        )
    )

    devices.register(
        Device(
            device_id="DEV-1002",
            owner_id="USR-1002",
            state=DeviceState.COMPLIANT,
            managed=True,
            last_verified=now
        )
    )

    resource = Resource(
        resource_id="RES-SEC-001",
        name="Security Operations Dashboard",
        sensitivity=ResourceSensitivity.RESTRICTED,
        owner_department="security"
    )

    policy = AccessPolicy(
        policy_id="POL-SEC-001",
        resource_id=resource.resource_id,
        allowed_roles=frozenset({
            Role.SECURITY_ANALYST,
            Role.ADMINISTRATOR
        }),
        allowed_actions=frozenset({
            Action.READ,
            Action.EXECUTE
        }),
        minimum_authentication=AuthenticationLevel.MFA,
        require_compliant_device=True,
        require_managed_device=True,
        maximum_risk=40,
        maximum_session_minutes=15,
        require_same_department=True
    )

    pdp = PolicyDecisionPoint([policy])

    pep = PolicyEnforcementPoint(
        pdp,
        identities,
        devices
    )

    pep.register_resource(resource)

    return identities, devices, pep, resource


def main():
    identities, devices, pep, resource = build_system()

    context = AccessContext(
        source_ip="192.0.2.10",
        location="Lucknow",
        risk_score=15,
        requested_at=datetime.now(timezone.utc)
    )

    print("\nZERO TRUST ACCESS EVALUATION")

    decision = pep.request_access(
        "USR-1001",
        "DEV-1001",
        resource.resource_id,
        Action.READ,
        context
    )

    print("Analyst:", decision.decision.value, decision.reason)

    employee_decision = pep.request_access(
        "USR-1002",
        "DEV-1002",
        resource.resource_id,
        Action.READ,
        context
    )

    print(
        "Employee:",
        employee_decision.decision.value,
        employee_decision.reason
    )

    risky_context = AccessContext(
        source_ip="198.51.100.20",
        location="Unknown",
        risk_score=85,
        requested_at=datetime.now(timezone.utc)
    )

    risky_decision = pep.request_access(
        "USR-1001",
        "DEV-1001",
        resource.resource_id,
        Action.READ,
        risky_context
    )

    print("High-risk request:", risky_decision.decision.value)

    grants = list(pep.grants.values())

    if grants:
        grant = grants[0]

        print(
            "Grant valid:",
            pep.validate_grant(
                grant.grant_id,
                grant.identity_id,
                grant.device_id,
                grant.resource_id,
                grant.action
            )
        )

        pep.revoke_grant(grant.grant_id)

        print(
            "Grant valid after revocation:",
            pep.validate_grant(
                grant.grant_id,
                grant.identity_id,
                grant.device_id,
                grant.resource_id,
                grant.action
            )
        )

    print("\nSECURITY REPORT")

    report = SecurityMonitor.summarize(pep.audit_log)
    print(json.dumps(report, indent=2))

    print("\nAUDIT EVENTS")

    for event in pep.audit_log:
        print(
            event.timestamp.isoformat(),
            event.identity_id,
            event.resource_id,
            event.action,
            event.decision,
            event.reason
        )


# ============================================================
# 7. Automated security tests
# ============================================================

class ZeroTrustTests(unittest.TestCase):

    def setUp(self):
        self.identities, self.devices, self.pep, self.resource = (
            build_system()
        )

        self.context = AccessContext(
            source_ip="192.0.2.15",
            location="Lucknow",
            risk_score=10,
            requested_at=datetime.now(timezone.utc)
        )

    def test_authorized_identity(self):
        decision = self.pep.request_access(
            "USR-1001",
            "DEV-1001",
            self.resource.resource_id,
            Action.READ,
            self.context
        )

        self.assertEqual(decision.decision, Decision.ALLOW)

    def test_unauthorized_role(self):
        decision = self.pep.request_access(
            "USR-1002",
            "DEV-1002",
            self.resource.resource_id,
            Action.READ,
            self.context
        )

        self.assertEqual(decision.decision, Decision.DENY)

    def test_device_ownership(self):
        decision = self.pep.request_access(
            "USR-1001",
            "DEV-1002",
            self.resource.resource_id,
            Action.READ,
            self.context
        )

        self.assertEqual(decision.decision, Decision.DENY)

    def test_risk_threshold(self):
        context = AccessContext(
            source_ip="198.51.100.1",
            location="Unknown",
            risk_score=90,
            requested_at=datetime.now(timezone.utc)
        )

        decision = self.pep.request_access(
            "USR-1001",
            "DEV-1001",
            self.resource.resource_id,
            Action.READ,
            context
        )

        self.assertEqual(decision.decision, Decision.DENY)

    def test_unauthorized_action(self):
        decision = self.pep.request_access(
            "USR-1001",
            "DEV-1001",
            self.resource.resource_id,
            Action.DELETE,
            self.context
        )

        self.assertEqual(decision.decision, Decision.DENY)

    def test_grant_revocation(self):
        self.pep.request_access(
            "USR-1001",
            "DEV-1001",
            self.resource.resource_id,
            Action.READ,
            self.context
        )

        grant = next(iter(self.pep.grants.values()))

        self.assertTrue(
            self.pep.validate_grant(
                grant.grant_id,
                "USR-1001",
                "DEV-1001",
                self.resource.resource_id,
                Action.READ
            )
        )

        self.pep.revoke_grant(grant.grant_id)

        self.assertFalse(
            self.pep.validate_grant(
                grant.grant_id,
                "USR-1001",
                "DEV-1001",
                self.resource.resource_id,
                Action.READ
            )
        )

    def test_expired_device_verification(self):
        device = self.devices.devices["DEV-1001"]

        device.last_verified = (
            datetime.now(timezone.utc) - timedelta(hours=1)
        )

        decision = self.pep.request_access(
            "USR-1001",
            "DEV-1001",
            self.resource.resource_id,
            Action.READ,
            self.context
        )

        self.assertEqual(decision.decision, Decision.DENY)

    def test_unknown_identity(self):
        decision = self.pep.request_access(
            "UNKNOWN",
            "DEV-1001",
            self.resource.resource_id,
            Action.READ,
            self.context
        )

        self.assertEqual(decision.decision, Decision.DENY)


if __name__ == "__main__":
    main()
    print("\nRUNNING SECURITY TESTS")
    unittest.main(argv=["zero_trust.py"], exit=False)
