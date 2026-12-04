'use strict';

/*
 * Data Security: Encryption at Rest and Encryption in Transit
 *
 * Node.js implementation using:
 * - AES-256-GCM authenticated encryption
 * - scrypt key derivation
 * - Cryptographic random number generation
 * - Key version management
 * - Event-driven security auditing
 * - TLS configuration and certificate verification
 * - Role-based access control
 * - Asynchronous encrypted file storage
 * - Security policy evaluation
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only
 */

const crypto = require('node:crypto');
const fs = require('node:fs/promises');
const path = require('node:path');
const tls = require('node:tls');
const EventEmitter = require('node:events');

class SecurityError extends Error {}
class IntegrityError extends SecurityError {}
class AuthorizationError extends SecurityError {}
class ValidationError extends SecurityError {}

const Classification = Object.freeze({
    PUBLIC: 'PUBLIC',
    INTERNAL: 'INTERNAL',
    CONFIDENTIAL: 'CONFIDENTIAL',
    RESTRICTED: 'RESTRICTED'
});

const RecordState = Object.freeze({
    ENCRYPTED: 'ENCRYPTED',
    DECRYPTED: 'DECRYPTED',
    CORRUPTED: 'CORRUPTED'
});

class SecurityPolicy {
    constructor({
        minimumTLS = 'TLSv1.2',
        requiredApprovals = 1,
        requireEncryptionAtRest = true,
        requireCertificateValidation = true
    } = {}) {
        this.minimumTLS = minimumTLS;
        this.requiredApprovals = requiredApprovals;
        this.requireEncryptionAtRest = requireEncryptionAtRest;
        this.requireCertificateValidation = requireCertificateValidation;

        if (!['TLSv1.2', 'TLSv1.3'].includes(minimumTLS)) {
            throw new ValidationError('Unsupported minimum TLS version.');
        }

        if (!Number.isInteger(requiredApprovals) || requiredApprovals < 0) {
            throw new ValidationError('Invalid approval requirement.');
        }
    }
}

class SecurityAudit extends EventEmitter {
    constructor() {
        super();
        this.events = [];

        this.on('security-event', event => {
            this.events.push(Object.freeze({
                ...event,
                timestamp: new Date().toISOString()
            }));

            console.log(
                `[AUDIT] ${event.action} | ${event.outcome} | ${event.subject}`
            );
        });
    }

    record(action, subject, outcome, details = {}) {
        this.emit('security-event', {
            action,
            subject,
            outcome,
            details
        });
    }
}

class AccessController {
    constructor() {
        this.permissions = new Map([
            ['DATA_OWNER', new Set(['encrypt', 'decrypt', 'read'])],
            ['SECURITY_ADMIN', new Set([
                'encrypt', 'decrypt', 'read', 'rotate'
            ])],
            ['APPLICATION', new Set(['encrypt', 'read'])],
            ['AUDITOR', new Set(['audit'])]
        ]);
    }

    authorize(role, operation) {
        const allowed = this.permissions.get(role);

        if (!allowed || !allowed.has(operation)) {
            throw new AuthorizationError(
                `Role ${role} cannot perform ${operation}.`
            );
        }
    }
}

class KeyManager {
    constructor() {
        this.keys = new Map();
        this.currentVersion = 0;
    }

    async rotate(password) {
        if (typeof password !== 'string' || password.length < 16) {
            throw new ValidationError(
                'Key password must contain at least 16 characters.'
            );
        }

        const salt = crypto.randomBytes(16);

        const derivedKey = await new Promise((resolve, reject) => {
            crypto.scrypt(
                password,
                salt,
                32,
                {
                    N: 16384,
                    r: 8,
                    p: 1,
                    maxmem: 64 * 1024 * 1024
                },
                (error, key) => {
                    if (error) reject(error);
                    else resolve(key);
                }
            );
        });

        this.currentVersion += 1;

        this.keys.set(this.currentVersion, {
            salt,
            key: derivedKey
        });

        return this.currentVersion;
    }

    get(version) {
        const entry = this.keys.get(version);

        if (!entry) {
            throw new SecurityError(
                `Encryption key version ${version} not found.`
            );
        }

        return entry;
    }
}

class EncryptionService {
    constructor(keyManager, audit) {
        this.keyManager = keyManager;
        this.audit = audit;
    }

    encrypt(recordId, classification, data) {
        this.validateInput(recordId, classification, data);

        const version = this.keyManager.currentVersion;

        if (version === 0) {
            throw new SecurityError('No active encryption key.');
        }

        const entry = this.keyManager.get(version);

        const nonce = crypto.randomBytes(12);
        const associatedData = Buffer.from(
            `${recordId}:${classification}:${version}`,
            'utf8'
        );

        const cipher = crypto.createCipheriv(
            'aes-256-gcm',
            entry.key,
            nonce
        );

        cipher.setAAD(associatedData);

        const plaintext = Buffer.from(
            JSON.stringify(data),
            'utf8'
        );

        const ciphertext = Buffer.concat([
            cipher.update(plaintext),
            cipher.final()
        ]);

        const tag = cipher.getAuthTag();

        const record = Object.freeze({
            recordId,
            classification,
            keyVersion: version,
            salt: entry.salt.toString('base64'),
            nonce: nonce.toString('base64'),
            ciphertext: ciphertext.toString('base64'),
            authenticationTag: tag.toString('base64'),
            state: RecordState.ENCRYPTED
        });

        this.audit.record(
            'ENCRYPT',
            recordId,
            'SUCCESS',
            { classification, version }
        );

        return record;
    }

    decrypt(record, role, accessController) {
        try {
            accessController.authorize(role, 'decrypt');

            this.validateRecord(record);

            const entry = this.keyManager.get(record.keyVersion);

            if (entry.salt.toString('base64') !== record.salt) {
                throw new IntegrityError('Key metadata mismatch.');
            }

            const associatedData = Buffer.from(
                `${record.recordId}:${record.classification}:${record.keyVersion}`,
                'utf8'
            );

            const decipher = crypto.createDecipheriv(
                'aes-256-gcm',
                entry.key,
                Buffer.from(record.nonce, 'base64')
            );

            decipher.setAAD(associatedData);

            decipher.setAuthTag(
                Buffer.from(record.authenticationTag, 'base64')
            );

            const plaintext = Buffer.concat([
                decipher.update(
                    Buffer.from(record.ciphertext, 'base64')
                ),
                decipher.final()
            ]);

            const result = JSON.parse(plaintext.toString('utf8'));

            this.audit.record(
                'DECRYPT',
                record.recordId,
                'SUCCESS',
                { role }
            );

            return result;
        } catch (error) {
            this.audit.record(
                'DECRYPT',
                record?.recordId || 'UNKNOWN',
                'FAILURE',
                { error: error.name }
            );

            if (
                error instanceof AuthorizationError ||
                error instanceof ValidationError ||
                error instanceof SecurityError
            ) {
                throw error;
            }

            throw new IntegrityError(
                'Decryption or authentication failed.'
            );
        }
    }

    validateInput(recordId, classification, data) {
        if (
            typeof recordId !== 'string' ||
            !/^[A-Za-z0-9_-]{1,100}$/.test(recordId)
        ) {
            throw new ValidationError('Invalid record identifier.');
        }

        if (!Object.values(Classification).includes(classification)) {
            throw new ValidationError('Invalid classification.');
        }

        if (
            data === null ||
            typeof data !== 'object' ||
            Array.isArray(data)
        ) {
            throw new ValidationError('Record must be a JSON object.');
        }

        const serialized = JSON.stringify(data);

        if (Buffer.byteLength(serialized, 'utf8') > 1024 * 1024) {
            throw new ValidationError('Record exceeds 1 MB.');
        }
    }

    validateRecord(record) {
        if (!record || typeof record !== 'object') {
            throw new ValidationError('Missing encrypted record.');
        }

        const required = [
            'recordId',
            'classification',
            'keyVersion',
            'salt',
            'nonce',
            'ciphertext',
            'authenticationTag'
        ];

        for (const field of required) {
            if (!(field in record)) {
                throw new ValidationError(`Missing field: ${field}`);
            }
        }

        if (
            !/^[A-Za-z0-9_-]{1,100}$/.test(record.recordId) ||
            !Object.values(Classification).includes(record.classification) ||
            !Number.isInteger(record.keyVersion) ||
            record.keyVersion < 1
        ) {
            throw new ValidationError('Invalid encrypted record metadata.');
        }

        const nonce = Buffer.from(record.nonce, 'base64');
        const tag = Buffer.from(record.authenticationTag, 'base64');
        const salt = Buffer.from(record.salt, 'base64');

        if (
            nonce.length !== 12 ||
            tag.length !== 16 ||
            salt.length !== 16 ||
            Buffer.from(record.ciphertext, 'base64').length > 1024 * 1024
        ) {
            throw new ValidationError('Invalid cryptographic parameters.');
        }
    }

    rotateRecord(record, role, accessController) {
        accessController.authorize(role, 'rotate');

        const plaintext = this.decrypt(
            record,
            role,
            accessController
        );

        return this.encrypt(
            record.recordId,
            record.classification,
            plaintext
        );
    }
}

class TransportSecurity {
    static createTLSOptions() {
        return {
            minVersion: 'TLSv1.2',
            rejectUnauthorized: true,
            checkServerIdentity: tls.checkServerIdentity
        };
    }

    static validateTLSOptions(options) {
        return (
            ['TLSv1.2', 'TLSv1.3'].includes(options.minVersion) &&
            options.rejectUnauthorized === true
        );
    }
}

class SecureFileStore {
    constructor(directory) {
        this.directory = path.resolve(directory);
    }

    async initialize() {
        await fs.mkdir(this.directory, {
            recursive: true,
            mode: 0o700
        });
    }

    async save(record) {
        const filename = `${record.recordId}.json`;

        if (!/^[A-Za-z0-9_-]+\.json$/.test(filename)) {
            throw new ValidationError('Unsafe filename.');
        }

        const destination = path.join(this.directory, filename);

        await fs.writeFile(
            destination,
            JSON.stringify(record, null, 2),
            {
                encoding: 'utf8',
                mode: 0o600,
                flag: 'wx'
            }
        );

        return destination;
    }

    async load(recordId) {
        if (!/^[A-Za-z0-9_-]{1,100}$/.test(recordId)) {
            throw new ValidationError('Invalid record identifier.');
        }

        const filename = path.join(
            this.directory,
            `${recordId}.json`
        );

        const content = await fs.readFile(filename, 'utf8');

        return JSON.parse(content);
    }
}

class SecurityCoordinator {
    constructor(policy, encryption, access, audit) {
        this.policy = policy;
        this.encryption = encryption;
        this.access = access;
        this.audit = audit;
    }

    evaluateStorage(record) {
        const permitted =
            this.policy.requireEncryptionAtRest &&
            record.state === RecordState.ENCRYPTED &&
            record.keyVersion > 0;

        return {
            permitted,
            reason: permitted
                ? 'Encrypted storage requirements satisfied.'
                : 'Storage encryption requirements not satisfied.'
        };
    }

    evaluateTransport(options) {
        const permitted =
            TransportSecurity.validateTLSOptions(options) &&
            (!this.policy.requireCertificateValidation ||
                options.rejectUnauthorized === true);

        return {
            permitted,
            reason: permitted
                ? 'Transport security requirements satisfied.'
                : 'Transport security requirements not satisfied.'
        };
    }
}

async function demonstrate() {
    console.log('\nDATA SECURITY: ENCRYPTION AT REST AND IN TRANSIT');
    console.log('='.repeat(65));

    const audit = new SecurityAudit();
    const access = new AccessController();
    const keys = new KeyManager();

    await keys.rotate('Initial-Enterprise-Key-2026!');

    const policy = new SecurityPolicy();

    const encryption = new EncryptionService(keys, audit);

    const coordinator = new SecurityCoordinator(
        policy,
        encryption,
        access,
        audit
    );

    const customer = {
        customerId: 501,
        name: 'Example Customer',
        accountBalance: 75000,
        department: 'Security Operations'
    };

    console.log('\n1. Encrypting sensitive data');

    const record = encryption.encrypt(
        'CUSTOMER_501',
        Classification.CONFIDENTIAL,
        customer
    );

    console.log('Encryption algorithm: AES-256-GCM');
    console.log('Key version:', record.keyVersion);
    console.log('Encrypted payload:', record.ciphertext.slice(0, 45));

    console.log('\n2. Evaluating storage policy');

    console.log(coordinator.evaluateStorage(record));

    console.log('\n3. Authorized decryption');

    const recovered = encryption.decrypt(
        record,
        'DATA_OWNER',
        access
    );

    console.log('Recovered record:', recovered);

    console.log('\n4. Unauthorized decryption');

    try {
        encryption.decrypt(record, 'APPLICATION', access);
    } catch (error) {
        console.log('Rejected:', error.message);
    }

    console.log('\n5. Detecting ciphertext modification');

    const tampered = {
        ...record,
        ciphertext: Buffer.from('modified data').toString('base64')
    };

    try {
        encryption.decrypt(tampered, 'DATA_OWNER', access);
    } catch (error) {
        console.log('Tampering rejected:', error.message);
    }

    console.log('\n6. Key rotation');

    await keys.rotate('Replacement-Enterprise-Key-2026!');

    const updated = encryption.rotateRecord(
        record,
        'SECURITY_ADMIN',
        access
    );

    console.log('Previous version:', record.keyVersion);
    console.log('New version:', updated.keyVersion);

    console.log(
        'Data preserved:',
        JSON.stringify(
            encryption.decrypt(updated, 'DATA_OWNER', access)
        ) === JSON.stringify(customer)
    );

    console.log('\n7. TLS transport policy');

    const tlsOptions = TransportSecurity.createTLSOptions();

    console.log('TLS minimum:', tlsOptions.minVersion);
    console.log('Certificate verification:', tlsOptions.rejectUnauthorized);

    console.log(
        coordinator.evaluateTransport(tlsOptions)
    );

    console.log('\n8. Secure file storage');

    const directory = path.join(
        process.cwd(),
        'secure-storage-demo'
    );

    const store = new SecureFileStore(directory);

    await store.initialize();

    const savedPath = await store.save(updated);

    console.log('Encrypted file:', savedPath);

    const loaded = await store.load('CUSTOMER_501');

    console.log(
        'Recovered from storage:',
        encryption.decrypt(loaded, 'DATA_OWNER', access)
    );

    console.log('\n9. Audit statistics');

    const failures = audit.events.filter(
        event => event.outcome === 'FAILURE'
    );

    console.log('Total events:', audit.events.length);
    console.log('Failed operations:', failures.length);

    console.log('\n10. Automated assertions');

    console.assert(
        recovered.customerId === 501,
        'Decryption test failed'
    );

    console.assert(
        updated.keyVersion === 2,
        'Key rotation test failed'
    );

    console.assert(
        coordinator.evaluateStorage(updated).permitted,
        'Storage policy test failed'
    );

    console.assert(
        coordinator.evaluateTransport(tlsOptions).permitted,
        'Transport policy test failed'
    );

    console.log('All demonstration assertions completed.');
}

demonstrate().catch(error => {
    console.error('SECURITY DEMONSTRATION FAILED:', error.message);
    process.exitCode = 1;
});
