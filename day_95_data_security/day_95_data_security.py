#!/usr/bin/env python3
"""
Data Security: Encryption at Rest and Encryption in Transit

Demonstrates:
- Data classification and security policies
- Password-based key derivation
- Authenticated encryption simulation using standard-library primitives
- Integrity verification and tamper detection
- Key rotation and version management
- TLS configuration and certificate verification
- Secure file storage
- Access control and audit logging
- Validation and automated tests

IMPORTANT:
The standard-library storage cipher below is an educational construction,
not production cryptography. Production storage must use a vetted
AES-256-GCM or ChaCha20-Poly1305 implementation.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import os
import secrets
import ssl
import tempfile
import unittest

from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)
logger = logging.getLogger("data-security")


class SecurityError(Exception):
    """Base exception for security-related failures."""


class IntegrityError(SecurityError):
    """Raised when encrypted data fails integrity verification."""


class AuthorizationError(SecurityError):
    """Raised when an operation is not authorized."""


class ConfigurationError(SecurityError):
    """Raised when a security configuration is invalid."""


class Classification(Enum):
    PUBLIC = "public"
    INTERNAL = "internal"
    CONFIDENTIAL = "confidential"
    RESTRICTED = "restricted"


class StorageState(Enum):
    ENCRYPTED = "encrypted"
    DECRYPTED = "decrypted"
    CORRUPTED = "corrupted"


@dataclass(frozen=True)
class SecurityPolicy:
    minimum_tls_version: ssl.TLSVersion = ssl.TLSVersion.TLSv1_2
    require_certificate_validation: bool = True
    require_encryption_at_rest: bool = True
    permitted_classifications: tuple = (
        Classification.INTERNAL,
        Classification.CONFIDENTIAL,
        Classification.RESTRICTED,
        Classification.PUBLIC,
    )


@dataclass
class AuditEvent:
    action: str
    subject: str
    outcome: str
    details: str


@dataclass
class EncryptedRecord:
    record_id: str
    classification: Classification
    key_version: int
    salt: str
    nonce: str
    ciphertext: str
    authentication_tag: str
    state: StorageState = StorageState.ENCRYPTED


class EducationalAuthenticatedCipher:
    """
    Educational encrypt-then-MAC construction.

    A password is converted into encryption and authentication keys
    using scrypt. A keyed hash generates a counter-mode keystream.
    HMAC-SHA256 authenticates the complete encrypted record.

    This construction is for learning only. It is not a replacement
    for standardized authenticated encryption such as AES-GCM.
    """

    @staticmethod
    def derive_keys(password: str, salt: bytes) -> tuple[bytes, bytes]:
        if not isinstance(password, str) or len(password) < 12:
            raise SecurityError("Password must contain at least 12 characters.")

        material = hashlib.scrypt(
            password.encode("utf-8"),
            salt=salt,
            n=2**14,
            r=8,
            p=1,
            dklen=64,
        )

        return material[:32], material[32:]

    @staticmethod
    def _keystream(key: bytes, nonce: bytes, length: int) -> bytes:
        output = bytearray()
        counter = 0

        while len(output) < length:
            block = hmac.new(
                key,
                b"educational-stream-v1" + nonce + counter.to_bytes(8, "big"),
                hashlib.sha256,
            ).digest()

            output.extend(block)
            counter += 1

        return bytes(output[:length])

    @classmethod
    def encrypt(
        cls,
        password: str,
        plaintext: bytes,
        associated_data: bytes,
    ) -> tuple[bytes, bytes, bytes, bytes]:
        salt = secrets.token_bytes(16)
        nonce = secrets.token_bytes(16)

        encryption_key, authentication_key = cls.derive_keys(
            password, salt
        )

        stream = cls._keystream(encryption_key, nonce, len(plaintext))

        ciphertext = bytes(
            value ^ stream_byte
            for value, stream_byte in zip(plaintext, stream)
        )

        authenticated_data = (
            b"educational-record-v1"
            + associated_data
            + salt
            + nonce
            + ciphertext
        )

        tag = hmac.new(
            authentication_key,
            authenticated_data,
            hashlib.sha256,
        ).digest()

        return salt, nonce, ciphertext, tag

    @classmethod
    def decrypt(
        cls,
        password: str,
        salt: bytes,
        nonce: bytes,
        ciphertext: bytes,
        tag: bytes,
        associated_data: bytes,
    ) -> bytes:
        encryption_key, authentication_key = cls.derive_keys(
            password, salt
        )

        authenticated_data = (
            b"educational-record-v1"
            + associated_data
            + salt
            + nonce
            + ciphertext
        )

        expected_tag = hmac.new(
            authentication_key,
            authenticated_data,
            hashlib.sha256,
        ).digest()

        if not hmac.compare_digest(expected_tag, tag):
            raise IntegrityError(
                "Authentication failed. Data may have been modified."
            )

        stream = cls._keystream(
            encryption_key,
            nonce,
            len(ciphertext),
        )

        return bytes(
            value ^ stream_byte
            for value, stream_byte in zip(ciphertext, stream)
        )


class KeyManager:
    """Manages versioned encryption keys for the demonstration."""

    def __init__(self):
        self._keys: dict[int, str] = {}
        self._current_version = 0

    def rotate(self, password: str) -> int:
        if len(password) < 12:
            raise SecurityError("Encryption password is too short.")

        self._current_version += 1
        self._keys[self._current_version] = password

        logger.info("Encryption key version %d activated.",
                    self._current_version)

        return self._current_version

    def get_key(self, version: int) -> str:
        try:
            return self._keys[version]
        except KeyError as exc:
            raise SecurityError(
                f"Unknown encryption key version: {version}"
            ) from exc

    @property
    def current_version(self) -> int:
        return self._current_version


class AuditLogger:
    def __init__(self):
        self.events: list[AuditEvent] = []

    def record(
        self,
        action: str,
        subject: str,
        outcome: str,
        details: str,
    ) -> None:
        self.events.append(
            AuditEvent(action, subject, outcome, details)
        )

        logger.info(
            "AUDIT action=%s subject=%s outcome=%s details=%s",
            action,
            subject,
            outcome,
            details,
        )


class AccessController:
    """Simple role-based authorization model."""

    PERMISSIONS = {
        "data_owner": {"encrypt", "decrypt", "read"},
        "security_admin": {"encrypt", "decrypt", "read", "rotate"},
        "application": {"encrypt", "read"},
        "auditor": {"audit"},
    }

    def authorize(self, role: str, operation: str) -> None:
        permissions = self.PERMISSIONS.get(role, set())

        if operation not in permissions:
            raise AuthorizationError(
                f"Role '{role}' cannot perform '{operation}'."
            )


class DataSecurityManager:
    def __init__(
        self,
        key_manager: KeyManager,
        policy: SecurityPolicy,
        audit: AuditLogger,
    ):
        self.key_manager = key_manager
        self.policy = policy
        self.audit = audit

    def encrypt_record(
        self,
        record_id: str,
        data: dict[str, Any],
        classification: Classification,
    ) -> EncryptedRecord:
        if not record_id or len(record_id) > 100:
            raise SecurityError("Invalid record identifier.")

        if classification not in self.policy.permitted_classifications:
            raise SecurityError("Classification is not permitted.")

        plaintext = json.dumps(
            data,
            sort_keys=True,
            separators=(",", ":"),
        ).encode("utf-8")

        version = self.key_manager.current_version

        if version == 0:
            raise SecurityError("No active encryption key.")

        password = self.key_manager.get_key(version)

        associated_data = (
            f"{record_id}:{classification.value}:{version}"
        ).encode("utf-8")

        salt, nonce, ciphertext, tag = (
            EducationalAuthenticatedCipher.encrypt(
                password,
                plaintext,
                associated_data,
            )
        )

        record = EncryptedRecord(
            record_id=record_id,
            classification=classification,
            key_version=version,
            salt=base64.b64encode(salt).decode("ascii"),
            nonce=base64.b64encode(nonce).decode("ascii"),
            ciphertext=base64.b64encode(ciphertext).decode("ascii"),
            authentication_tag=base64.b64encode(tag).decode("ascii"),
        )

        self.audit.record(
            "ENCRYPT",
            record_id,
            "SUCCESS",
            f"classification={classification.value}",
        )

        return record

    def decrypt_record(
        self,
        record: EncryptedRecord,
        role: str,
        access_controller: AccessController,
    ) -> dict[str, Any]:
        try:
            access_controller.authorize(role, "decrypt")

            password = self.key_manager.get_key(
                record.key_version
            )

            associated_data = (
                f"{record.record_id}:"
                f"{record.classification.value}:"
                f"{record.key_version}"
            ).encode("utf-8")

            plaintext = EducationalAuthenticatedCipher.decrypt(
                password,
                base64.b64decode(record.salt, validate=True),
                base64.b64decode(record.nonce, validate=True),
                base64.b64decode(record.ciphertext, validate=True),
                base64.b64decode(
                    record.authentication_tag,
                    validate=True,
                ),
                associated_data,
            )

            result = json.loads(plaintext.decode("utf-8"))

            record.state = StorageState.DECRYPTED

            self.audit.record(
                "DECRYPT",
                record.record_id,
                "SUCCESS",
                f"role={role}",
            )

            return result

        except Exception as exc:
            self.audit.record(
                "DECRYPT",
                record.record_id,
                "FAILURE",
                type(exc).__name__,
            )
            raise

    def rotate_record(
        self,
        record: EncryptedRecord,
        role: str,
        access_controller: AccessController,
    ) -> EncryptedRecord:
        access_controller.authorize(role, "rotate")

        original = self.decrypt_record(
            record,
            role,
            access_controller,
        )

        replacement = self.encrypt_record(
            record.record_id,
            original,
            record.classification,
        )

        self.audit.record(
            "KEY_ROTATION",
            record.record_id,
            "SUCCESS",
            f"version={replacement.key_version}",
        )

        return replacement


class TransportSecurity:
    """Builds a secure TLS client configuration."""

    @staticmethod
    def create_client_context(
        minimum_version: ssl.TLSVersion = ssl.TLSVersion.TLSv1_2,
    ) -> ssl.SSLContext:
        if minimum_version < ssl.TLSVersion.TLSv1_2:
            raise ConfigurationError(
                "TLS versions below 1.2 are prohibited."
            )

        context = ssl.create_default_context(
            purpose=ssl.Purpose.SERVER_AUTH
        )

        context.minimum_version = minimum_version
        context.check_hostname = True
        context.verify_mode = ssl.CERT_REQUIRED

        return context

    @staticmethod
    def validate_connection(context: ssl.SSLContext) -> bool:
        return (
            context.verify_mode == ssl.CERT_REQUIRED
            and context.check_hostname
            and context.minimum_version >= ssl.TLSVersion.TLSv1_2
        )


class SecureFileStore:
    """Stores serialized encrypted records without plaintext exposure."""

    def __init__(self, directory: Path):
        self.directory = directory.resolve()
        self.directory.mkdir(parents=True, exist_ok=True)

    def save(self, record: EncryptedRecord) -> Path:
        filename = f"{record.record_id}.json"

        if not filename.replace(".json", "").isalnum():
            raise SecurityError("Unsafe record filename.")

        destination = (self.directory / filename).resolve()

        if destination.parent != self.directory:
            raise SecurityError("Path traversal detected.")

        content = {
            "record_id": record.record_id,
            "classification": record.classification.value,
            "key_version": record.key_version,
            "salt": record.salt,
            "nonce": record.nonce,
            "ciphertext": record.ciphertext,
            "authentication_tag": record.authentication_tag,
        }

        # Exclusive creation prevents silently overwriting existing records.
        flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL

        if hasattr(os, "O_NOFOLLOW"):
            flags |= os.O_NOFOLLOW

        fd = os.open(destination, flags, 0o600)

        try:
            with os.fdopen(fd, "w", encoding="utf-8") as file:
                json.dump(content, file)
                file.flush()
                os.fsync(file.fileno())
        except Exception:
            destination.unlink(missing_ok=True)
            raise

        return destination


def demonstrate():
    print("\nDATA SECURITY DEMONSTRATION")
    print("=" * 55)

    key_manager = KeyManager()
    key_manager.rotate("Initial-Production-Key-2026!")

    audit = AuditLogger()
    access = AccessController()

    manager = DataSecurityManager(
        key_manager,
        SecurityPolicy(),
        audit,
    )

    sensitive_data = {
        "customer_id": 10045,
        "account_balance": 125000.75,
        "department": "Information Security",
        "status": "ACTIVE",
    }

    record = manager.encrypt_record(
        "CUSTOMER10045",
        sensitive_data,
        Classification.CONFIDENTIAL,
    )

    print("\n1. Encrypted storage")
    print("Record ID:", record.record_id)
    print("Key version:", record.key_version)
    print("Ciphertext:", record.ciphertext[:50] + "...")

    print("\n2. Authorized decryption")

    decrypted = manager.decrypt_record(
        record,
        "data_owner",
        access,
    )

    assert decrypted == sensitive_data
    print("Decrypted data:", decrypted)

    print("\n3. Unauthorized access")

    try:
        manager.decrypt_record(
            record,
            "application",
            access,
        )
    except AuthorizationError as exc:
        print("Access rejected:", exc)

    print("\n4. Tamper detection")

    corrupted = EncryptedRecord(
        **{
            **record.__dict__,
            "ciphertext": base64.b64encode(
                b"modified ciphertext"
            ).decode("ascii"),
        }
    )

    try:
        manager.decrypt_record(
            corrupted,
            "data_owner",
            access,
        )
    except IntegrityError as exc:
        print("Integrity verification rejected data:", exc)

    print("\n5. Key rotation")

    key_manager.rotate("Replacement-Secure-Key-2026!")

    rotated = manager.rotate_record(
        record,
        "security_admin",
        access,
    )

    assert rotated.key_version == 2

    recovered = manager.decrypt_record(
        rotated,
        "data_owner",
        access,
    )

    assert recovered == sensitive_data

    print("Previous key version:", record.key_version)
    print("Current key version:", rotated.key_version)

    print("\n6. TLS transport configuration")

    context = TransportSecurity.create_client_context()

    assert TransportSecurity.validate_connection(context)

    print("Minimum TLS:", context.minimum_version.name)
    print("Certificate validation:", context.verify_mode.name)
    print("Hostname verification:", context.check_hostname)

    print("\n7. Secure file storage")

    with tempfile.TemporaryDirectory() as temporary_directory:
        store = SecureFileStore(Path(temporary_directory))
        saved_path = store.save(rotated)

        print("Encrypted record saved:", saved_path.name)
        print("File permissions:", oct(saved_path.stat().st_mode & 0o777))

    print("\n8. Security audit")

    for event in audit.events:
        print(
            event.action,
            event.subject,
            event.outcome,
        )


class SecurityTests(unittest.TestCase):

    def setUp(self):
        self.keys = KeyManager()
        self.keys.rotate("Testing-Secure-Key-2026!")

        self.audit = AuditLogger()
        self.access = AccessController()

        self.manager = DataSecurityManager(
            self.keys,
            SecurityPolicy(),
            self.audit,
        )

    def test_encryption_and_decryption(self):
        data = {"account": 123, "balance": 5000}

        record = self.manager.encrypt_record(
            "TEST001",
            data,
            Classification.INTERNAL,
        )

        result = self.manager.decrypt_record(
            record,
            "data_owner",
            self.access,
        )

        self.assertEqual(data, result)

    def test_wrong_password_fails_integrity(self):
        record = self.manager.encrypt_record(
            "TEST002",
            {"secret": "value"},
            Classification.CONFIDENTIAL,
        )

        self.keys._keys[1] = "Different-Secure-Key-2026!"

        with self.assertRaises(IntegrityError):
            self.manager.decrypt_record(
                record,
                "data_owner",
                self.access,
            )

    def test_unauthorized_decryption(self):
        record = self.manager.encrypt_record(
            "TEST003",
            {"secret": "value"},
            Classification.INTERNAL,
        )

        with self.assertRaises(AuthorizationError):
            self.manager.decrypt_record(
                record,
                "application",
                self.access,
            )

    def test_tamper_detection(self):
        record = self.manager.encrypt_record(
            "TEST004",
            {"secret": "value"},
            Classification.RESTRICTED,
        )

        record.authentication_tag = base64.b64encode(
            secrets.token_bytes(32)
        ).decode("ascii")

        with self.assertRaises(IntegrityError):
            self.manager.decrypt_record(
                record,
                "data_owner",
                self.access,
            )

    def test_invalid_tls_version(self):
        with self.assertRaises(ConfigurationError):
            TransportSecurity.create_client_context(
                ssl.TLSVersion.TLSv1
            )

    def test_key_rotation(self):
        record = self.manager.encrypt_record(
            "TEST005",
            {"value": 100},
            Classification.INTERNAL,
        )

        self.keys.rotate("Second-Secure-Key-2026!")

        updated = self.manager.rotate_record(
            record,
            "security_admin",
            self.access,
        )

        self.assertEqual(2, updated.key_version)

    def test_no_active_key(self):
        empty_manager = DataSecurityManager(
            KeyManager(),
            SecurityPolicy(),
            AuditLogger(),
        )

        with self.assertRaises(SecurityError):
            empty_manager.encrypt_record(
                "TEST006",
                {"value": 1},
                Classification.INTERNAL,
            )


if __name__ == "__main__":
    demonstrate()

    print("\nRUNNING AUTOMATED TESTS")
    print("=" * 55)

    unittest.main(argv=["security.py"], exit=False)
