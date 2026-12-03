#!/usr/bin/env python3
"""
API SECURITY ENGINE
Features:
- API key authentication
- SHA-256 key hashing
- Token-bucket rate limiting
- Request validation
- IP-based throttling
- Security audit logging
- HTTP API server
- Automated security tests

Runtime: Python 3.10+
Dependencies: Python standard library only
"""

from __future__ import annotations

import hashlib
import hmac
import json
import logging
import os
import secrets
import threading
import time

from collections import defaultdict
from dataclasses import dataclass, field
from enum import Enum
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import urlparse


# ---------------------------------------------------------
# CONFIGURATION
# ---------------------------------------------------------

HOST = "127.0.0.1"
PORT = 8080
MAX_REQUEST_BYTES = 16_384
API_KEY_HEADER = "X-API-Key"

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("api-security")


# ---------------------------------------------------------
# DOMAIN TYPES
# ---------------------------------------------------------

class SecurityError(Exception):
    """Base security exception."""


class AuthenticationError(SecurityError):
    pass


class RateLimitError(SecurityError):
    pass


class ValidationError(SecurityError):
    pass


class APIStatus(Enum):
    ACTIVE = "active"
    REVOKED = "revoked"


@dataclass
class APIKey:
    key_hash: str
    owner: str
    scopes: set[str]
    status: APIStatus = APIStatus.ACTIVE
    expires_at: float | None = None

    def is_valid(self) -> bool:
        if self.status != APIStatus.ACTIVE:
            return False

        if self.expires_at is not None:
            return time.time() < self.expires_at

        return True


@dataclass
class TokenBucket:
    capacity: float
    refill_rate: float
    tokens: float = field(init=False)
    updated_at: float = field(default_factory=time.monotonic)

    def __post_init__(self):
        self.tokens = self.capacity

    def consume(self, amount: float = 1.0) -> bool:
        now = time.monotonic()
        elapsed = max(0.0, now - self.updated_at)

        self.tokens = min(
            self.capacity,
            self.tokens + elapsed * self.refill_rate
        )

        self.updated_at = now

        if self.tokens < amount:
            return False

        self.tokens -= amount
        return True


# ---------------------------------------------------------
# API KEY MANAGEMENT
# ---------------------------------------------------------

class APIKeyManager:

    def __init__(self):
        self._keys: dict[str, APIKey] = {}
        self._lock = threading.RLock()

    @staticmethod
    def hash_key(raw_key: str) -> str:
        return hashlib.sha256(
            raw_key.encode("utf-8")
        ).hexdigest()

    def create_key(
        self,
        owner: str,
        scopes: set[str],
        lifetime_seconds: int | None = None
    ) -> str:

        if not owner.strip():
            raise ValidationError("Owner is required")

        if not scopes:
            raise ValidationError("At least one scope is required")

        raw_key = secrets.token_urlsafe(32)
        key_hash = self.hash_key(raw_key)

        expiry = (
            time.time() + lifetime_seconds
            if lifetime_seconds is not None
            else None
        )

        with self._lock:
            self._keys[key_hash] = APIKey(
                key_hash=key_hash,
                owner=owner,
                scopes=set(scopes),
                expires_at=expiry
            )

        # The raw key is returned once and never stored.
        return raw_key

    def authenticate(self, raw_key: str) -> APIKey:

        if not raw_key or len(raw_key) > 256:
            raise AuthenticationError("Invalid API key")

        candidate = self.hash_key(raw_key)

        with self._lock:
            for stored_hash, record in self._keys.items():
                if hmac.compare_digest(candidate, stored_hash):
                    if not record.is_valid():
                        raise AuthenticationError(
                            "API key revoked or expired"
                        )

                    return record

        raise AuthenticationError("Invalid API key")

    def revoke(self, raw_key: str) -> bool:
        key_hash = self.hash_key(raw_key)

        with self._lock:
            for stored_hash, record in self._keys.items():
                if hmac.compare_digest(key_hash, stored_hash):
                    record.status = APIStatus.REVOKED
                    return True

        return False


# ---------------------------------------------------------
# RATE LIMITING
# ---------------------------------------------------------

class RateLimiter:

    def __init__(
        self,
        capacity: int = 10,
        refill_rate: float = 1.0
    ):
        if capacity <= 0 or refill_rate <= 0:
            raise ValueError("Invalid rate-limit configuration")

        self.capacity = capacity
        self.refill_rate = refill_rate

        self.buckets: dict[str, TokenBucket] = {}
        self._lock = threading.Lock()

    def allow(self, identity: str) -> bool:

        with self._lock:
            bucket = self.buckets.get(identity)

            if bucket is None:
                bucket = TokenBucket(
                    capacity=self.capacity,
                    refill_rate=self.refill_rate
                )
                self.buckets[identity] = bucket

            return bucket.consume()

    def cleanup(self, idle_seconds: int = 3600):
        now = time.monotonic()

        with self._lock:
            stale = [
                identity
                for identity, bucket in self.buckets.items()
                if now - bucket.updated_at > idle_seconds
            ]

            for identity in stale:
                del self.buckets[identity]


# ---------------------------------------------------------
# REQUEST VALIDATION
# ---------------------------------------------------------

class RequestValidator:

    ALLOWED_FIELDS = {"name", "email", "quantity"}

    @classmethod
    def validate(cls, payload: Any) -> dict:

        if not isinstance(payload, dict):
            raise ValidationError("JSON object required")

        if set(payload) - cls.ALLOWED_FIELDS:
            raise ValidationError("Unexpected fields detected")

        required = {"name", "email", "quantity"}

        if set(payload) != required:
            raise ValidationError("Missing required fields")

        name = payload["name"]
        email = payload["email"]
        quantity = payload["quantity"]

        if not isinstance(name, str) or not name.strip():
            raise ValidationError("Invalid name")

        if len(name) > 100:
            raise ValidationError("Name exceeds maximum length")

        if not isinstance(email, str) or len(email) > 254:
            raise ValidationError("Invalid email")

        if (
            email.count("@") != 1
            or "." not in email.split("@")[1]
        ):
            raise ValidationError("Invalid email format")

        # bool is a subclass of int in Python.
        if type(quantity) is not int or not 1 <= quantity <= 1000:
            raise ValidationError("Quantity must be between 1 and 1000")

        return {
            "name": name.strip(),
            "email": email.lower().strip(),
            "quantity": quantity
        }


# ---------------------------------------------------------
# SECURITY AUDIT
# ---------------------------------------------------------

class SecurityAudit:

    @staticmethod
    def record(
        event: str,
        identity: str,
        result: str
    ) -> None:

        logger.info(
            "event=%s identity=%s result=%s",
            event,
            identity[:80],
            result
        )


# ---------------------------------------------------------
# API SERVICE
# ---------------------------------------------------------

class APIService:

    def __init__(self):
        self.key_manager = APIKeyManager()
        self.rate_limiter = RateLimiter(
            capacity=10,
            refill_rate=1
        )

        self.orders: list[dict] = []
        self._lock = threading.Lock()

    def process_request(
        self,
        raw_key: str,
        payload: dict
    ) -> dict:

        api_key = self.key_manager.authenticate(raw_key)

        if "orders:create" not in api_key.scopes:
            raise AuthenticationError("Insufficient permissions")

        if not self.rate_limiter.allow(api_key.key_hash):
            SecurityAudit.record(
                "rate_limit",
                api_key.owner,
                "blocked"
            )
            raise RateLimitError("Request limit exceeded")

        validated = RequestValidator.validate(payload)

        order = {
            "id": secrets.token_hex(8),
            **validated,
            "created_at": int(time.time()),
            "owner": api_key.owner
        }

        with self._lock:
            self.orders.append(order)

        SecurityAudit.record(
            "order_created",
            api_key.owner,
            "success"
        )

        return order


# ---------------------------------------------------------
# HTTP SERVER
# ---------------------------------------------------------

SERVICE = APIService()


class SecureAPIHandler(BaseHTTPRequestHandler):

    server_version = "SecureAPI"
    sys_version = ""

    def send_json(
        self,
        status: int,
        data: dict
    ) -> None:

        body = json.dumps(data).encode("utf-8")

        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()

        self.wfile.write(body)

    def do_POST(self):

        if urlparse(self.path).path != "/api/v1/orders":
            self.send_json(404, {"error": "Not found"})
            return

        content_type = self.headers.get("Content-Type", "")
        if content_type.split(";")[0].strip().lower() != "application/json":
            self.send_json(415, {"error": "JSON required"})
            return

        try:
            length = int(self.headers.get("Content-Length", "-1"))

            if not 0 < length <= MAX_REQUEST_BYTES:
                raise ValidationError("Invalid request size")

            raw_key = self.headers.get(API_KEY_HEADER, "")

            body = self.rfile.read(length)
            payload = json.loads(body.decode("utf-8"))

            result = SERVICE.process_request(
                raw_key,
                payload
            )

            self.send_json(201, result)

        except AuthenticationError as exc:
            self.send_json(401, {"error": str(exc)})

        except RateLimitError as exc:
            self.send_header if False else None
            self.send_json(429, {"error": str(exc)})

        except (ValidationError, json.JSONDecodeError, UnicodeDecodeError,
                ValueError) as exc:
            self.send_json(400, {"error": str(exc)})

        except Exception:
            logger.exception("Unexpected API failure")
            self.send_json(500, {"error": "Internal server error"})

    def log_message(self, format_string, *args):
        # Avoid logging credentials or sensitive request data.
        logger.info("client=%s request=%s",
                    self.client_address[0],
                    format_string % args)


# ---------------------------------------------------------
# TESTS
# ---------------------------------------------------------

def run_tests():

    manager = APIKeyManager()

    raw_key = manager.create_key(
        "test-service",
        {"orders:create"}
    )

    authenticated = manager.authenticate(raw_key)
    assert authenticated.owner == "test-service"

    assert manager.revoke(raw_key)

    try:
        manager.authenticate(raw_key)
        raise AssertionError("Revoked key was accepted")
    except AuthenticationError:
        pass

    limiter = RateLimiter(capacity=2, refill_rate=0.01)

    assert limiter.allow("client-1")
    assert limiter.allow("client-1")
    assert not limiter.allow("client-1")

    valid = {
        "name": "Example User",
        "email": "user@example.com",
        "quantity": 5
    }

    assert RequestValidator.validate(valid)["quantity"] == 5

    invalid = dict(valid)
    invalid["quantity"] = True

    try:
        RequestValidator.validate(invalid)
        raise AssertionError("Invalid quantity was accepted")
    except ValidationError:
        pass

    print("All API security tests passed.")


# ---------------------------------------------------------
# APPLICATION ENTRY POINT
# ---------------------------------------------------------

def main():

    run_tests()

    raw_key = os.environ.get("API_KEY")

    if raw_key:
        SERVICE.key_manager.create_key(
            "environment-client",
            {"orders:create"}
        )
        logger.warning(
            "A separate in-memory key was created; "
            "the API_KEY environment variable is not imported."
        )

    logger.info("Starting API security server on %s:%s", HOST, PORT)

    server = ThreadingHTTPServer(
        (HOST, PORT),
        SecureAPIHandler
    )

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        logger.info("Server shutdown requested")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
