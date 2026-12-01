'use strict';

/**
 * Security Architecture: Authentication, Sessions, Tokens,
 * OAuth 2.0, PKCE and JWT.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 *
 * Implements:
 * - Asynchronous password hashing
 * - Account authentication and lockout
 * - Event-driven authentication lifecycle
 * - Server-side session management
 * - Opaque access and refresh tokens
 * - HS256 JWT
 * - OAuth state and PKCE validation
 * - Refresh-token rotation and replay detection
 * - Role-based access control
 * - Security audit events
 */

const crypto = require('node:crypto');
const { EventEmitter } = require('node:events');

const PASSWORD_ITERATIONS = 600000;
const PASSWORD_KEY_LENGTH = 32;
const MAX_LOGIN_FAILURES = 5;

class SecurityError extends Error {}
class AuthenticationError extends SecurityError {}
class AuthorizationError extends SecurityError {}
class TokenError extends SecurityError {}
class ValidationError extends SecurityError {}

function randomToken(bytes = 32) {
    return crypto.randomBytes(bytes).toString('base64url');
}

function sha256(value) {
    return crypto.createHash('sha256').update(value).digest('hex');
}

function safeEqual(a, b) {
    const left = Buffer.from(a);
    const right = Buffer.from(b);

    return left.length === right.length &&
        crypto.timingSafeEqual(left, right);
}

function validateString(value, name, min, max) {
    if (
        typeof value !== 'string' ||
        value.length < min ||
        value.length > max
    ) {
        throw new ValidationError(`Invalid ${name}`);
    }

    return value;
}

function encodeJSON(value) {
    return Buffer.from(
        JSON.stringify(value)
    ).toString('base64url');
}

function decodeJSON(value) {
    try {
        return JSON.parse(
            Buffer.from(value, 'base64url').toString('utf8')
        );
    } catch {
        throw new TokenError('Invalid JWT JSON');
    }
}

class PasswordHasher {
    static async hash(password) {
        validateString(password, 'password', 12, 256);

        const salt = crypto.randomBytes(16);

        const derivedKey = await new Promise((resolve, reject) => {
            crypto.pbkdf2(
                password,
                salt,
                PASSWORD_ITERATIONS,
                PASSWORD_KEY_LENGTH,
                'sha256',
                (error, key) => {
                    if (error) reject(error);
                    else resolve(key);
                }
            );
        });

        return {
            salt: salt.toString('base64'),
            hash: derivedKey.toString('base64'),
            iterations: PASSWORD_ITERATIONS
        };
    }

    static async verify(password, credentials) {
        const candidate = await new Promise((resolve, reject) => {
            crypto.pbkdf2(
                password,
                Buffer.from(credentials.salt, 'base64'),
                credentials.iterations,
                PASSWORD_KEY_LENGTH,
                'sha256',
                (error, key) => {
                    if (error) reject(error);
                    else resolve(key);
                }
            );
        });

        return safeEqual(
            candidate.toString('base64'),
            credentials.hash
        );
    }
}

class JWTService {
    constructor(secret) {
        if (!Buffer.isBuffer(secret) || secret.length < 32) {
            throw new ValidationError('JWT key must be at least 32 bytes');
        }

        this.secret = secret;
        this.revokedIdentifiers = new Set();
    }

    sign(payload, lifetimeSeconds = 900) {
        if (!Number.isInteger(lifetimeSeconds) ||
            lifetimeSeconds <= 0 ||
            lifetimeSeconds > 3600) {
            throw new ValidationError('Invalid JWT lifetime');
        }

        const now = Math.floor(Date.now() / 1000);

        const header = {
            alg: 'HS256',
            typ: 'JWT'
        };

        const claims = {
            ...payload,
            iat: now,
            exp: now + lifetimeSeconds,
            jti: randomToken(16),
            iss: 'enterprise-security',
            aud: 'enterprise-api'
        };

        const input = `${encodeJSON(header)}.${encodeJSON(claims)}`;

        const signature = crypto
            .createHmac('sha256', this.secret)
            .update(input)
            .digest('base64url');

        return `${input}.${signature}`;
    }

    verify(token) {
        validateString(token, 'JWT', 1, 16384);

        const parts = token.split('.');

        if (parts.length !== 3) {
            throw new TokenError('Malformed JWT');
        }

        const [encodedHeader, encodedPayload, signature] = parts;

        const header = decodeJSON(encodedHeader);
        const claims = decodeJSON(encodedPayload);

        if (
            header.alg !== 'HS256' ||
            header.typ !== 'JWT'
        ) {
            throw new TokenError('Unsupported JWT algorithm');
        }

        const input = `${encodedHeader}.${encodedPayload}`;

        const expected = crypto
            .createHmac('sha256', this.secret)
            .update(input)
            .digest('base64url');

        if (!safeEqual(expected, signature)) {
            throw new TokenError('Invalid signature');
        }

        const now = Math.floor(Date.now() / 1000);

        if (
            !Number.isSafeInteger(claims.exp) ||
            !Number.isSafeInteger(claims.iat) ||
            claims.exp <= now ||
            claims.iat > now + 30 ||
            claims.iat >= claims.exp
        ) {
            throw new TokenError('Expired or invalid JWT timestamps');
        }

        if (
            claims.iss !== 'enterprise-security' ||
            claims.aud !== 'enterprise-api' ||
            typeof claims.sub !== 'string' ||
            !Array.isArray(claims.roles) ||
            typeof claims.jti !== 'string'
        ) {
            throw new TokenError('Invalid JWT claims');
        }

        if (this.revokedIdentifiers.has(claims.jti)) {
            throw new TokenError('JWT revoked');
        }

        return claims;
    }

    revoke(token) {
        const claims = this.verify(token);
        this.revokedIdentifiers.add(claims.jti);
    }
}

class SessionManager {
    constructor() {
        this.sessions = new Map();
    }

    create(userId, lifetime = 1800) {
        if (!Number.isInteger(lifetime) ||
            lifetime < 60 ||
            lifetime > 86400) {
            throw new ValidationError('Invalid session lifetime');
        }

        const now = Date.now();

        const session = {
            id: randomToken(32),
            userId,
            createdAt: now,
            expiresAt: now + lifetime * 1000,
            csrfToken: randomToken(32),
            revoked: false
        };

        this.sessions.set(session.id, session);

        return Object.freeze({ ...session });
    }

    validate(sessionId, options = {}) {
        const session = this.sessions.get(sessionId);

        if (!session || session.revoked) {
            throw new AuthenticationError('Invalid session');
        }

        if (session.expiresAt <= Date.now()) {
            session.revoked = true;
            throw new AuthenticationError('Session expired');
        }

        if (options.requireCSRF) {
            if (
                typeof options.csrfToken !== 'string' ||
                !safeEqual(session.csrfToken, options.csrfToken)
            ) {
                throw new AuthenticationError('CSRF validation failed');
            }
        }

        return Object.freeze({ ...session });
    }

    revoke(sessionId) {
        const session = this.sessions.get(sessionId);

        if (session) {
            session.revoked = true;
        }
    }

    revokeUser(userId) {
        for (const session of this.sessions.values()) {
            if (session.userId === userId) {
                session.revoked = true;
            }
        }
    }
}

class TokenManager {
    constructor() {
        this.records = new Map();
        this.compromisedFamilies = new Set();
    }

    issue(userId, type, lifetime, familyId = randomToken(16)) {
        if (!['access', 'refresh'].includes(type)) {
            throw new ValidationError('Unsupported token type');
        }

        if (!Number.isInteger(lifetime) || lifetime <= 0) {
            throw new ValidationError('Invalid token lifetime');
        }

        const token = randomToken(48);
        const digest = sha256(token);

        this.records.set(digest, {
            userId,
            type,
            familyId,
            expiresAt: Date.now() + lifetime * 1000,
            revoked: false
        });

        return token;
    }

    validate(token, expectedType) {
        if (typeof token !== 'string') {
            throw new TokenError('Invalid token');
        }

        const record = this.records.get(sha256(token));

        if (
            !record ||
            record.revoked ||
            record.type !== expectedType ||
            record.expiresAt <= Date.now() ||
            this.compromisedFamilies.has(record.familyId)
        ) {
            throw new TokenError('Invalid or expired token');
        }

        return record;
    }

    rotate(refreshToken, accountService) {
        const digest = sha256(refreshToken);
        const record = this.records.get(digest);

        if (!record || record.type !== 'refresh') {
            throw new TokenError('Unknown refresh token');
        }

        if (record.revoked) {
            // Reuse of an already rotated token compromises its family.
            this.compromisedFamilies.add(record.familyId);

            for (const entry of this.records.values()) {
                if (entry.familyId === record.familyId) {
                    entry.revoked = true;
                }
            }

            throw new TokenError('Refresh token replay detected');
        }

        if (
            record.expiresAt <= Date.now() ||
            this.compromisedFamilies.has(record.familyId)
        ) {
            throw new TokenError('Refresh token expired or compromised');
        }

        if (!accountService.isActive(record.userId)) {
            throw new AuthenticationError('Account unavailable');
        }

        record.revoked = true;

        return {
            accessToken: this.issue(
                record.userId,
                'access',
                900,
                record.familyId
            ),
            refreshToken: this.issue(
                record.userId,
                'refresh',
                604800,
                record.familyId
            )
        };
    }
}

class OAuthPKCE {
    constructor() {
        this.transactions = new Map();
    }

    begin(redirectUri, verifier) {
        if (redirectUri !== 'https://client.example/callback') {
            throw new ValidationError('Unregistered redirect URI');
        }

        validateString(verifier, 'PKCE verifier', 43, 128);

        const state = randomToken(32);

        const challenge = crypto
            .createHash('sha256')
            .update(verifier)
            .digest('base64url');

        this.transactions.set(state, {
            challenge,
            redirectUri,
            expiresAt: Date.now() + 300000,
            consumed: false
        });

        return { state, challenge };
    }

    complete(state, verifier) {
        const transaction = this.transactions.get(state);

        if (!transaction || transaction.consumed) {
            throw new AuthenticationError('Invalid OAuth state');
        }

        if (transaction.expiresAt <= Date.now()) {
            throw new AuthenticationError('OAuth transaction expired');
        }

        const challenge = crypto
            .createHash('sha256')
            .update(verifier)
            .digest('base64url');

        if (!safeEqual(transaction.challenge, challenge)) {
            throw new AuthenticationError('PKCE verification failed');
        }

        transaction.consumed = true;

        return {
            redirectUri: transaction.redirectUri,
            authenticated: true
        };
    }
}

class AccountService extends EventEmitter {
    constructor() {
        super();

        this.accounts = new Map();
        this.sessions = new SessionManager();
        this.tokens = new TokenManager();
        this.jwt = new JWTService(crypto.randomBytes(32));
        this.oauth = new OAuthPKCE();
    }

    isActive(userId) {
        const account = [...this.accounts.values()].find(
            item => item.id === userId
        );

        return account?.status === 'active';
    }

    async register(username, password, roles = ['user']) {
        username = validateString(username, 'username', 3, 64)
            .trim()
            .toLowerCase();

        if (!/^[a-z0-9._-]+$/.test(username)) {
            throw new ValidationError('Invalid username characters');
        }

        if (this.accounts.has(username)) {
            throw new ValidationError('Account already exists');
        }

        if (!Array.isArray(roles) || roles.length === 0) {
            throw new ValidationError('At least one role is required');
        }

        const credentials = await PasswordHasher.hash(password);

        const account = {
            id: randomToken(16),
            username,
            credentials,
            roles: [...new Set(roles)],
            status: 'active',
            failedAttempts: 0
        };

        this.accounts.set(username, account);

        this.emit('account.registered', {
            userId: account.id,
            username
        });

        return account;
    }

    async authenticate(username, password) {
        const account = this.accounts.get(username.toLowerCase());

        if (!account || account.status !== 'active') {
            throw new AuthenticationError('Invalid credentials');
        }

        if (account.failedAttempts >= MAX_LOGIN_FAILURES) {
            account.status = 'locked';

            throw new AuthenticationError('Account locked');
        }

        const valid = await PasswordHasher.verify(
            password,
            account.credentials
        );

        if (!valid) {
            account.failedAttempts++;

            if (account.failedAttempts >= MAX_LOGIN_FAILURES) {
                account.status = 'locked';
                this.sessions.revokeUser(account.id);
            }

            this.emit('authentication.failed', {
                username,
                attempts: account.failedAttempts
            });

            throw new AuthenticationError('Invalid credentials');
        }

        account.failedAttempts = 0;

        this.emit('authentication.succeeded', {
            userId: account.id
        });

        return account;
    }

    createSession(account) {
        return this.sessions.create(account.id);
    }

    issueJWT(account) {
        return this.jwt.sign({
            sub: account.id,
            roles: account.roles
        });
    }

    authorize(account, requiredRole) {
        if (account.status !== 'active') {
            throw new AuthorizationError('Account unavailable');
        }

        if (!account.roles.includes(requiredRole)) {
            throw new AuthorizationError('Insufficient permissions');
        }

        return true;
    }
}

async function runTests() {
    const assert = require('node:assert/strict');

    const service = new AccountService();

    const events = [];

    service.on('authentication.succeeded', event => {
        events.push(event);
    });

    const account = await service.register(
        'enterprise_admin',
        'Strong-Enterprise-Password-2026!',
        ['user', 'admin']
    );

    const authenticated = await service.authenticate(
        'enterprise_admin',
        'Strong-Enterprise-Password-2026!'
    );

    assert.equal(authenticated.id, account.id);

    const session = service.createSession(account);

    assert.equal(
        service.sessions.validate(session.id).userId,
        account.id
    );

    assert.throws(
        () => service.sessions.validate(session.id, {
            requireCSRF: true,
            csrfToken: 'invalid'
        }),
        AuthenticationError
    );

    service.sessions.validate(session.id, {
        requireCSRF: true,
        csrfToken: session.csrfToken
    });

    const jwt = service.issueJWT(account);

    assert.equal(service.jwt.verify(jwt).sub, account.id);

    service.jwt.revoke(jwt);

    assert.throws(() => service.jwt.verify(jwt), TokenError);

    const refresh = service.tokens.issue(
        account.id,
        'refresh',
        3600
    );

    const rotated = service.tokens.rotate(refresh, service);

    service.tokens.validate(rotated.accessToken, 'access');

    assert.throws(
        () => service.tokens.rotate(refresh, service),
        TokenError
    );

    assert.throws(
        () => service.tokens.validate(rotated.accessToken, 'access'),
        TokenError
    );

    const verifier = randomToken(48);

    const transaction = service.oauth.begin(
        'https://client.example/callback',
        verifier
    );

    assert.equal(
        service.oauth.complete(
            transaction.state,
            verifier
        ).authenticated,
        true
    );

    assert.throws(
        () => service.oauth.complete(transaction.state, verifier),
        AuthenticationError
    );

    assert.equal(service.authorize(account, 'admin'), true);

    assert.throws(
        () => service.authorize(account, 'finance'),
        AuthorizationError
    );

    assert.equal(events.length, 1);

    console.log('All authentication architecture tests passed.');
    console.log('User:', account.username);
    console.log('Session validation: SUCCESS');
    console.log('JWT validation and revocation: SUCCESS');
    console.log('Refresh-token rotation and replay detection: SUCCESS');
    console.log('OAuth PKCE validation: SUCCESS');
    console.log('Role-based authorization: SUCCESS');
}

async function main() {
    const service = new AccountService();

    service.on('authentication.failed', event => {
        console.warn('Security event:', event);
    });

    try {
        await runTests();
    } catch (error) {
        console.error(error.name, error.message);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = {
    AccountService,
    JWTService,
    SessionManager,
    TokenManager,
    OAuthPKCE,
    PasswordHasher,
    AuthenticationError,
    AuthorizationError,
    TokenError,
    ValidationError
};
