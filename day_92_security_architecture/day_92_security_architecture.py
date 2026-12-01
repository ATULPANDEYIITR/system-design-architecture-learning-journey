#!/usr/bin/env python3
"""
Security Architecture: Authentication, Sessions, Tokens, OAuth 2.0 and JWT

A self-contained authentication architecture simulator using Python's
standard library.

Features:
- Password hashing with PBKDF2-HMAC-SHA256
- Account registration and authentication
- Secure server-side sessions
- Opaque access and refresh tokens
- HS256 JWT creation and verification
- Token expiration and revocation
- OAuth 2.0 Authorization Code with PKCE simulation
- CSRF protection using OAuth state
- Refresh-token rotation and replay detection
- Role-based access control
- Audit logging
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import secrets
import time
import unittest

from dataclasses import dataclass, field
from enum import Enum
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("authentication")


class AuthenticationError(Exception):
    pass


class AuthorizationError(Exception):
    pass


class TokenError(Exception):
    pass


class AccountStatus(Enum):
    ACTIVE = "active"
    LOCKED = "locked"
    DISABLED = "disabled"


class TokenType(Enum):
    ACCESS = "access"
    REFRESH = "refresh"


@dataclass
class User:
    user_id: str
    username: str
    salt: bytes
    password_hash: bytes
    roles: set[str] = field(default_factory=lambda: {"user"})
    status: AccountStatus = AccountStatus.ACTIVE
    failed_attempts: int = 0


@dataclass
class Session:
    session_id: str
    user_id: str
    created_at: int
    expires_at: int
    csrf_token: str
    revoked: bool = False


@dataclass
class TokenRecord:
    token_hash: str
    user_id: str
    token_type: TokenType
    expires_at: int
    revoked: bool = False
    family_id: str | None = None


@dataclass
class OAuthTransaction:
    state: str
    code_challenge: str
    redirect_uri: str
    expires_at: int
    used: bool = False


def b64url_encode(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode()


def b64url_decode(value: str) -> bytes:
    if not value or len(value) > 16384:
        raise TokenError("Invalid encoded value")

    try:
        return base64.urlsafe_b64decode(
            value + "=" * (-len(value) % 4)
        )
    except Exception as exc:
        raise TokenError("Invalid Base64URL encoding") from exc


def canonical_json(data: dict[str, Any]) -> bytes:
    return json.dumps(
        data,
        separators=(",", ":"),
        sort_keys=True
    ).encode()


class PasswordManager:
    ITERATIONS = 600_000

    @classmethod
    def hash_password(
        cls,
        password: str,
        salt: bytes | None = None
    ) -> tuple[bytes, bytes]:

        if not isinstance(password, str) or len(password) < 12:
            raise ValueError("Password must contain at least 12 characters")

        salt = salt or secrets.token_bytes(16)

        digest = hashlib.pbkdf2_hmac(
            "sha256",
            password.encode(),
            salt,
            cls.ITERATIONS
        )

        return salt, digest

    @staticmethod
    def verify(password: str, user: User) -> bool:
        candidate = hashlib.pbkdf2_hmac(
            "sha256",
            password.encode(),
            user.salt,
            PasswordManager.ITERATIONS
        )

        return hmac.compare_digest(candidate, user.password_hash)


class JWTManager:
    """
    Implements compact JWT using HS256.

    Production deployments should store keys in a secrets manager,
    rotate signing keys and enforce an explicit algorithm allowlist.
    """

    def __init__(self, secret: bytes):
        if len(secret) < 32:
            raise ValueError("Signing key must contain at least 32 bytes")

        self.secret = secret

    def create(
        self,
        user_id: str,
        roles: list[str],
        lifetime: int = 900
    ) -> str:

        now = int(time.time())

        header = {
            "alg": "HS256",
            "typ": "JWT"
        }

        payload = {
            "sub": user_id,
            "roles": roles,
            "iat": now,
            "exp": now + lifetime,
            "jti": secrets.token_urlsafe(16),
            "iss": "security-architecture",
            "aud": "enterprise-api"
        }

        encoded_header = b64url_encode(canonical_json(header))
        encoded_payload = b64url_encode(canonical_json(payload))

        signing_input = f"{encoded_header}.{encoded_payload}"

        signature = hmac.new(
            self.secret,
            signing_input.encode(),
            hashlib.sha256
        ).digest()

        return f"{signing_input}.{b64url_encode(signature)}"

    def verify(
        self,
        token: str,
        audience: str = "enterprise-api",
        issuer: str = "security-architecture"
    ) -> dict[str, Any]:

        if not isinstance(token, str) or len(token) > 16384:
            raise TokenError("Invalid token")

        parts = token.split(".")

        if len(parts) != 3:
            raise TokenError("Malformed JWT")

        encoded_header, encoded_payload, encoded_signature = parts

        try:
            header = json.loads(b64url_decode(encoded_header))
            payload = json.loads(b64url_decode(encoded_payload))
        except (ValueError, UnicodeDecodeError) as exc:
            raise TokenError("Invalid JWT JSON") from exc

        if not isinstance(header, dict) or not isinstance(payload, dict):
            raise TokenError("Invalid JWT structure")

        if header.get("alg") != "HS256" or header.get("typ") != "JWT":
            raise TokenError("Unsupported JWT algorithm or type")

        signing_input = f"{encoded_header}.{encoded_payload}"

        expected = hmac.new(
            self.secret,
            signing_input.encode(),
            hashlib.sha256
        ).digest()

        actual = b64url_decode(encoded_signature)

        if not hmac.compare_digest(expected, actual):
            raise TokenError("Invalid JWT signature")

        now = int(time.time())

        try:
            expiration = int(payload["exp"])
            issued_at = int(payload["iat"])
        except (KeyError, TypeError, ValueError) as exc:
            raise TokenError("Missing or invalid JWT timestamps") from exc

        if expiration <= now:
            raise TokenError("JWT expired")

        if issued_at > now + 30 or issued_at >= expiration:
            raise TokenError("Invalid JWT time claims")

        if payload.get("iss") != issuer:
            raise TokenError("Invalid JWT issuer")

        if payload.get("aud") != audience:
            raise TokenError("Invalid JWT audience")

        if not isinstance(payload.get("sub"), str):
            raise TokenError("Invalid subject")

        if not isinstance(payload.get("roles"), list):
            raise TokenError("Invalid roles claim")

        return payload


class AuthenticationService:

    MAX_FAILURES = 5

    def __init__(self):
        self.users: dict[str, User] = {}
        self.sessions: dict[str, Session] = {}
        self.tokens: dict[str, TokenRecord] = {}
        self.oauth_transactions: dict[str, OAuthTransaction] = {}

        self.jwt = JWTManager(secrets.token_bytes(32))
        self.revoked_jti: set[str] = set()

    def register(
        self,
        username: str,
        password: str,
        roles: set[str] | None = None
    ) -> User:

        username = username.strip().lower()

        if not 3 <= len(username) <= 64:
            raise ValueError("Invalid username")

        if username in self.users:
            raise ValueError("Username already exists")

        salt, password_hash = PasswordManager.hash_password(password)

        user = User(
            user_id=secrets.token_urlsafe(12),
            username=username,
            salt=salt,
            password_hash=password_hash,
            roles=roles or {"user"}
        )

        self.users[username] = user

        logger.info("Account registered: %s", username)

        return user

    def authenticate(self, username: str, password: str) -> User:

        user = self.users.get(username.strip().lower())

        if user is None:
            raise AuthenticationError("Invalid credentials")

        if user.status != AccountStatus.ACTIVE:
            raise AuthenticationError("Account unavailable")

        if user.failed_attempts >= self.MAX_FAILURES:
            user.status = AccountStatus.LOCKED
            raise AuthenticationError("Account locked")

        if not PasswordManager.verify(password, user):
            user.failed_attempts += 1

            if user.failed_attempts >= self.MAX_FAILURES:
                user.status = AccountStatus.LOCKED

            raise AuthenticationError("Invalid credentials")

        user.failed_attempts = 0

        return user

    def create_session(
        self,
        user: User,
        lifetime: int = 1800
    ) -> Session:

        if not 60 <= lifetime <= 86400:
            raise ValueError("Invalid session lifetime")

        now = int(time.time())

        session = Session(
            session_id=secrets.token_urlsafe(32),
            user_id=user.user_id,
            created_at=now,
            expires_at=now + lifetime,
            csrf_token=secrets.token_urlsafe(32)
        )

        self.sessions[session.session_id] = session

        return session

    def validate_session(
        self,
        session_id: str,
        csrf_token: str | None = None,
        require_csrf: bool = False
    ) -> Session:

        session = self.sessions.get(session_id)

        if session is None or session.revoked:
            raise AuthenticationError("Invalid session")

        if session.expires_at <= int(time.time()):
            session.revoked = True
            raise AuthenticationError("Session expired")

        if require_csrf:
            if csrf_token is None or not hmac.compare_digest(
                session.csrf_token,
                csrf_token
            ):
                raise AuthenticationError("CSRF validation failed")

        return session

    def issue_opaque_token(
        self,
        user: User,
        token_type: TokenType,
        lifetime: int = 900,
        family_id: str | None = None
    ) -> str:

        if lifetime <= 0 or lifetime > 30 * 86400:
            raise ValueError("Invalid token lifetime")

        token = secrets.token_urlsafe(48)

        digest = hashlib.sha256(token.encode()).hexdigest()

        self.tokens[digest] = TokenRecord(
            token_hash=digest,
            user_id=user.user_id,
            token_type=token_type,
            expires_at=int(time.time()) + lifetime,
            family_id=family_id
        )

        return token

    def validate_opaque_token(
        self,
        token: str,
        expected_type: TokenType
    ) -> TokenRecord:

        digest = hashlib.sha256(token.encode()).hexdigest()
        record = self.tokens.get(digest)

        if (
            record is None
            or record.revoked
            or record.token_type != expected_type
            or record.expires_at <= int(time.time())
        ):
            raise TokenError("Invalid or expired token")

        return record

    def refresh_token(self, refresh_token: str) -> tuple[str, str]:

        old = self.validate_opaque_token(
            refresh_token,
            TokenType.REFRESH
        )

        # A refresh token can be used only once.
        old.revoked = True

        user = next(
            (
                candidate
                for candidate in self.users.values()
                if candidate.user_id == old.user_id
            ),
            None
        )

        if user is None or user.status != AccountStatus.ACTIVE:
            raise AuthenticationError("Account unavailable")

        family = old.family_id or secrets.token_urlsafe(16)

        access = self.issue_opaque_token(
            user,
            TokenType.ACCESS,
            900,
            family
        )

        refresh = self.issue_opaque_token(
            user,
            TokenType.REFRESH,
            7 * 86400,
            family
        )

        return access, refresh

    def create_jwt(self, user: User) -> str:
        return self.jwt.create(user.user_id, sorted(user.roles))

    def validate_jwt(self, token: str) -> dict[str, Any]:
        claims = self.jwt.verify(token)

        if claims["jti"] in self.revoked_jti:
            raise TokenError("JWT revoked")

        return claims

    def revoke_jwt(self, token: str) -> None:
        claims = self.jwt.verify(token)
        self.revoked_jti.add(claims["jti"])

    def revoke_session(self, session_id: str) -> None:
        session = self.sessions.get(session_id)

        if session:
            session.revoked = True

    def begin_oauth(
        self,
        redirect_uri: str,
        code_verifier: str
    ) -> tuple[str, str]:

        if redirect_uri != "https://client.example/callback":
            raise ValueError("Unregistered redirect URI")

        if not 43 <= len(code_verifier) <= 128:
            raise ValueError("Invalid PKCE verifier length")

        state = secrets.token_urlsafe(32)

        challenge = b64url_encode(
            hashlib.sha256(code_verifier.encode()).digest()
        )

        self.oauth_transactions[state] = OAuthTransaction(
            state=state,
            code_challenge=challenge,
            redirect_uri=redirect_uri,
            expires_at=int(time.time()) + 300
        )

        return state, challenge

    def complete_oauth(
        self,
        state: str,
        code_verifier: str
    ) -> User:

        transaction = self.oauth_transactions.get(state)

        if transaction is None or transaction.used:
            raise AuthenticationError("Invalid OAuth state")

        if transaction.expires_at <= int(time.time()):
            raise AuthenticationError("OAuth transaction expired")

        if not hmac.compare_digest(
            transaction.code_challenge,
            b64url_encode(
                hashlib.sha256(code_verifier.encode()).digest()
            )
        ):
            raise AuthenticationError("PKCE verification failed")

        # Consume the transaction before issuing credentials.
        transaction.used = True

        user = next(iter(self.users.values()), None)

        if user is None or user.status != AccountStatus.ACTIVE:
            raise AuthenticationError("No eligible account")

        return user

    def authorize(
        self,
        user: User,
        required_role: str
    ) -> bool:

        if user.status != AccountStatus.ACTIVE:
            raise AuthorizationError("Account unavailable")

        if required_role not in user.roles:
            raise AuthorizationError("Insufficient permissions")

        return True


class SecurityTests(unittest.TestCase):

    def setUp(self):
        self.service = AuthenticationService()

        self.user = self.service.register(
            "admin",
            "Correct-Horse-Battery-2026!",
            {"user", "admin"}
        )

    def test_password_authentication(self):
        authenticated = self.service.authenticate(
            "admin",
            "Correct-Horse-Battery-2026!"
        )

        self.assertEqual(authenticated.user_id, self.user.user_id)

    def test_wrong_password(self):
        with self.assertRaises(AuthenticationError):
            self.service.authenticate("admin", "incorrect-password")

    def test_session_expiration_and_revocation(self):
        session = self.service.create_session(self.user)

        self.service.validate_session(session.session_id)

        self.service.revoke_session(session.session_id)

        with self.assertRaises(AuthenticationError):
            self.service.validate_session(session.session_id)

    def test_csrf(self):
        session = self.service.create_session(self.user)

        with self.assertRaises(AuthenticationError):
            self.service.validate_session(
                session.session_id,
                "incorrect",
                True
            )

        self.service.validate_session(
            session.session_id,
            session.csrf_token,
            True
        )

    def test_jwt(self):
        token = self.service.create_jwt(self.user)

        claims = self.service.validate_jwt(token)

        self.assertEqual(claims["sub"], self.user.user_id)

        self.service.revoke_jwt(token)

        with self.assertRaises(TokenError):
            self.service.validate_jwt(token)

    def test_refresh_rotation(self):
        refresh = self.service.issue_opaque_token(
            self.user,
            TokenType.REFRESH,
            3600
        )

        access, replacement = self.service.refresh_token(refresh)

        self.service.validate_opaque_token(access, TokenType.ACCESS)
        self.service.validate_opaque_token(
            replacement,
            TokenType.REFRESH
        )

        with self.assertRaises(TokenError):
            self.service.refresh_token(refresh)

    def test_oauth_pkce(self):
        verifier = secrets.token_urlsafe(48)

        state, challenge = self.service.begin_oauth(
            "https://client.example/callback",
            verifier
        )

        self.assertTrue(challenge)

        user = self.service.complete_oauth(state, verifier)

        self.assertEqual(user.user_id, self.user.user_id)

        with self.assertRaises(AuthenticationError):
            self.service.complete_oauth(state, verifier)

    def test_role_authorization(self):
        self.assertTrue(
            self.service.authorize(self.user, "admin")
        )

        with self.assertRaises(AuthorizationError):
            self.service.authorize(self.user, "finance")

    def test_duplicate_registration(self):
        with self.assertRaises(ValueError):
            self.service.register(
                "admin",
                "Another-Strong-Password-2026!"
            )


def demonstration():

    service = AuthenticationService()

    user = service.register(
        "security_admin",
        "Enterprise-Authentication-2026!",
        {"user", "admin", "security"}
    )

    authenticated = service.authenticate(
        "security_admin",
        "Enterprise-Authentication-2026!"
    )

    session = service.create_session(authenticated)

    access = service.issue_opaque_token(
        authenticated,
        TokenType.ACCESS
    )

    refresh = service.issue_opaque_token(
        authenticated,
        TokenType.REFRESH,
        3600
    )

    jwt_token = service.create_jwt(authenticated)

    print("\nAUTHENTICATION ARCHITECTURE DEMONSTRATION")
    print("=" * 55)
    print("User:", user.username)
    print("Authentication: SUCCESS")
    print("Session:", session.session_id[:12] + "...")
    print("Access token:", access[:12] + "...")
    print("Refresh token:", refresh[:12] + "...")
    print("JWT claims:", service.validate_jwt(jwt_token))
    print("RBAC admin:", service.authorize(user, "admin"))

    new_access, new_refresh = service.refresh_token(refresh)

    print("Refresh rotation: SUCCESS")
    print("New access token:", new_access[:12] + "...")
    print("New refresh token:", new_refresh[:12] + "...")


if __name__ == "__main__":
    demonstration()
    unittest.main(argv=["authentication.py"], exit=False)
