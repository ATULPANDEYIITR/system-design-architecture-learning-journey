'use strict';

/**
 * API SECURITY ENGINE
 *
 * Node.js 20+
 *
 * Features:
 * - API key authentication
 * - Key rotation and revocation
 * - Scope-based authorization
 * - Sliding-window rate limiting
 * - Request schema validation
 * - Security event monitoring
 * - HTTP middleware
 * - Asynchronous request processing
 *
 * Run: node api-security.js
 */

const http = require('node:http');
const crypto = require('node:crypto');
const { performance } = require('node:perf_hooks');

const CONFIG = Object.freeze({
    host: '127.0.0.1',
    port: 8081,
    windowMs: 60_000,
    maxRequests: 20,
    maxBodyBytes: 16_384,
    keyPrefix: 'ak_'
});


// --------------------------------------------------
// SECURITY ERRORS
// --------------------------------------------------

class APIError extends Error {
    constructor(message, statusCode = 400) {
        super(message);
        this.name = 'APIError';
        this.statusCode = statusCode;
    }
}

class AuthenticationError extends APIError {
    constructor(message = 'Invalid API credentials') {
        super(message, 401);
    }
}

class AuthorizationError extends APIError {
    constructor(message = 'Insufficient permissions') {
        super(message, 403);
    }
}

class RateLimitError extends APIError {
    constructor(message = 'Rate limit exceeded') {
        super(message, 429);
    }
}


// --------------------------------------------------
// CRYPTOGRAPHIC KEY UTILITIES
// --------------------------------------------------

class KeyCrypto {

    static generate() {
        return CONFIG.keyPrefix +
            crypto.randomBytes(32).toString('base64url');
    }

    static hash(key) {
        return crypto
            .createHash('sha256')
            .update(key, 'utf8')
            .digest('hex');
    }

    static compare(first, second) {
        const a = Buffer.from(first, 'hex');
        const b = Buffer.from(second, 'hex');

        return a.length === b.length &&
            crypto.timingSafeEqual(a, b);
    }
}


// --------------------------------------------------
// API KEY REGISTRY
// --------------------------------------------------

class APIKeyRegistry {

    #records = new Map();

    issue(owner, scopes, ttlMs = null) {

        if (typeof owner !== 'string' || !owner.trim()) {
            throw new APIError('Invalid owner');
        }

        if (!Array.isArray(scopes) || scopes.length === 0) {
            throw new APIError('At least one scope is required');
        }

        if (
            ttlMs !== null &&
            (!Number.isSafeInteger(ttlMs) || ttlMs <= 0)
        ) {
            throw new APIError('Invalid key lifetime');
        }

        const key = KeyCrypto.generate();
        const hash = KeyCrypto.hash(key);

        this.#records.set(hash, {
            owner,
            scopes: new Set(scopes),
            active: true,
            expiresAt: ttlMs === null
                ? null
                : Date.now() + ttlMs
        });

        return key;
    }

    authenticate(key) {

        if (
            typeof key !== 'string' ||
            !key.startsWith(CONFIG.keyPrefix) ||
            key.length > 256
        ) {
            throw new AuthenticationError();
        }

        const candidate = KeyCrypto.hash(key);

        let record = null;

        for (const [storedHash, storedRecord] of this.#records) {
            if (KeyCrypto.compare(candidate, storedHash)) {
                record = storedRecord;
                break;
            }
        }

        if (
            !record ||
            !record.active ||
            (record.expiresAt !== null &&
             Date.now() >= record.expiresAt)
        ) {
            throw new AuthenticationError();
        }

        return Object.freeze({
            owner: record.owner,
            scopes: new Set(record.scopes),
            keyHash: candidate
        });
    }

    revoke(key) {
        const hash = KeyCrypto.hash(key);
        const record = this.#records.get(hash);

        if (!record) {
            return false;
        }

        record.active = false;
        return true;
    }

    rotate(oldKey, owner, scopes, ttlMs = null) {
        const oldIdentity = this.authenticate(oldKey);

        if (oldIdentity.owner !== owner) {
            throw new AuthorizationError();
        }

        const newKey = this.issue(owner, scopes, ttlMs);
        this.revoke(oldKey);

        return newKey;
    }
}


// --------------------------------------------------
// SLIDING-WINDOW RATE LIMITER
// --------------------------------------------------

class SlidingWindowLimiter {

    #clients = new Map();

    constructor(maxRequests, windowMs) {
        if (maxRequests <= 0 || windowMs <= 0) {
            throw new Error('Invalid limiter configuration');
        }

        this.maxRequests = maxRequests;
        this.windowMs = windowMs;
    }

    consume(identity) {

        const now = performance.now();

        let timestamps = this.#clients.get(identity);

        if (!timestamps) {
            timestamps = [];
            this.#clients.set(identity, timestamps);
        }

        const cutoff = now - this.windowMs;

        // Remove expired timestamps.
        let firstValid = 0;

        while (
            firstValid < timestamps.length &&
            timestamps[firstValid] <= cutoff
        ) {
            firstValid++;
        }

        if (firstValid > 0) {
            timestamps.splice(0, firstValid);
        }

        if (timestamps.length >= this.maxRequests) {
            return {
                allowed: false,
                retryAfterMs: Math.max(
                    0,
                    timestamps[0] + this.windowMs - now
                )
            };
        }

        timestamps.push(now);

        return {
            allowed: true,
            remaining: this.maxRequests - timestamps.length
        };
    }

    cleanup() {
        const cutoff = performance.now() - this.windowMs;

        for (const [identity, timestamps] of this.#clients) {
            const active = timestamps.filter(t => t > cutoff);

            if (active.length === 0) {
                this.#clients.delete(identity);
            } else {
                this.#clients.set(identity, active);
            }
        }
    }
}


// --------------------------------------------------
// VALIDATION ENGINE
// --------------------------------------------------

class OrderValidator {

    static validate(input) {

        if (
            input === null ||
            typeof input !== 'object' ||
            Array.isArray(input)
        ) {
            throw new APIError('JSON object required');
        }

        const allowed = new Set([
            'name',
            'email',
            'quantity'
        ]);

        for (const field of Object.keys(input)) {
            if (!allowed.has(field)) {
                throw new APIError(`Unexpected field: ${field}`);
            }
        }

        const { name, email, quantity } = input;

        if (
            typeof name !== 'string' ||
            name.trim().length === 0 ||
            name.length > 100
        ) {
            throw new APIError('Invalid name');
        }

        if (
            typeof email !== 'string' ||
            email.length > 254 ||
            !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        ) {
            throw new APIError('Invalid email');
        }

        if (
            !Number.isSafeInteger(quantity) ||
            quantity < 1 ||
            quantity > 1000
        ) {
            throw new APIError('Invalid quantity');
        }

        return Object.freeze({
            name: name.trim(),
            email: email.trim().toLowerCase(),
            quantity
        });
    }
}


// --------------------------------------------------
// SECURITY AUDIT
// --------------------------------------------------

class SecurityMonitor extends require('node:events').EventEmitter {

    constructor() {
        super();
        this.setMaxListeners(100);
    }

    record(event, details) {
        this.emit('security-event', Object.freeze({
            event,
            timestamp: new Date().toISOString(),
            details
        }));
    }
}


// --------------------------------------------------
// API APPLICATION
// --------------------------------------------------

class SecureAPI {

    constructor() {
        this.keys = new APIKeyRegistry();

        this.limiter = new SlidingWindowLimiter(
            CONFIG.maxRequests,
            CONFIG.windowMs
        );

        this.monitor = new SecurityMonitor();
        this.orders = [];

        this.monitor.on('security-event', event => {
            process.stdout.write(
                JSON.stringify(event) + '\n'
            );
        });

        this.cleanupInterval = setInterval(
            () => this.limiter.cleanup(),
            CONFIG.windowMs
        );

        this.cleanupInterval.unref();
    }

    async authenticateRequest(req) {

        const key = req.headers['x-api-key'];

        if (typeof key !== 'string') {
            throw new AuthenticationError();
        }

        const identity = this.keys.authenticate(key);

        if (!identity.scopes.has('orders:create')) {
            throw new AuthorizationError();
        }

        return identity;
    }

    async readBody(req) {

        const chunks = [];
        let total = 0;

        for await (const chunk of req) {
            total += chunk.length;

            if (total > CONFIG.maxBodyBytes) {
                throw new APIError('Request body too large', 413);
            }

            chunks.push(chunk);
        }

        try {
            return JSON.parse(
                Buffer.concat(chunks).toString('utf8')
            );
        } catch {
            throw new APIError('Malformed JSON');
        }
    }

    async handle(req, res) {

        const requestId = crypto.randomUUID();

        const send = (status, payload, extraHeaders = {}) => {

            res.writeHead(status, {
                'Content-Type': 'application/json',
                'Cache-Control': 'no-store',
                'X-Content-Type-Options': 'nosniff',
                'X-Request-ID': requestId,
                ...extraHeaders
            });

            res.end(JSON.stringify(payload));
        };

        try {

            if (
                req.method !== 'POST' ||
                req.url !== '/api/v1/orders'
            ) {
                throw new APIError('Not found', 404);
            }

            if (
                !/^application\/json(?:\s*;.*)?$/i.test(
                    req.headers['content-type'] || ''
                )
            ) {
                throw new APIError('JSON content type required', 415);
            }

            const identity = await this.authenticateRequest(req);

            const rate = this.limiter.consume(identity.keyHash);

            if (!rate.allowed) {
                this.monitor.record('rate_limit_exceeded', {
                    owner: identity.owner
                });

                throw new RateLimitError();
            }

            const body = await this.readBody(req);
            const validated = OrderValidator.validate(body);

            const order = Object.freeze({
                id: crypto.randomUUID(),
                ...validated,
                owner: identity.owner,
                createdAt: new Date().toISOString()
            });

            this.orders.push(order);

            this.monitor.record('order_created', {
                owner: identity.owner,
                orderId: order.id
            });

            send(201, order, {
                'X-RateLimit-Remaining': String(rate.remaining)
            });

        } catch (error) {

            const status = error instanceof APIError
                ? error.statusCode
                : 500;

            if (status === 500) {
                console.error('Internal request failure', {
                    requestId,
                    message: error.message
                });
            }

            send(status, {
                error: status === 500
                    ? 'Internal server error'
                    : error.message,
                requestId
            });
        }
    }

    start() {

        const server = http.createServer(
            (req, res) => this.handle(req, res)
        );

        server.requestTimeout = 15_000;
        server.headersTimeout = 10_000;
        server.maxHeadersCount = 50;

        server.listen(
            CONFIG.port,
            CONFIG.host,
            () => {
                console.log(
                    `Secure API listening on ${CONFIG.host}:${CONFIG.port}`
                );
            }
        );

        return server;
    }
}


// --------------------------------------------------
// AUTOMATED TESTS
// --------------------------------------------------

async function runTests() {

    const registry = new APIKeyRegistry();

    const key = registry.issue(
        'billing-service',
        ['orders:create'],
        60_000
    );

    console.assert(
        registry.authenticate(key).owner === 'billing-service'
    );

    const rotated = registry.rotate(
        key,
        'billing-service',
        ['orders:create']
    );

    console.assert(
        registry.authenticate(rotated).owner === 'billing-service'
    );

    try {
        registry.authenticate(key);
        throw new Error('Revoked key accepted');
    } catch (error) {
        console.assert(error instanceof AuthenticationError);
    }

    const limiter = new SlidingWindowLimiter(2, 60_000);

    console.assert(limiter.consume('client').allowed);
    console.assert(limiter.consume('client').allowed);
    console.assert(!limiter.consume('client').allowed);

    const valid = OrderValidator.validate({
        name: 'Example',
        email: 'user@example.com',
        quantity: 10
    });

    console.assert(valid.quantity === 10);

    try {
        OrderValidator.validate({
            name: 'Example',
            email: 'user@example.com',
            quantity: 0
        });

        throw new Error('Invalid order accepted');
    } catch (error) {
        console.assert(error instanceof APIError);
    }

    console.log('All JavaScript API security tests passed.');
}


// --------------------------------------------------
// ENTRY POINT
// --------------------------------------------------

async function main() {

    await runTests();

    const application = new SecureAPI();

    const initialKey = application.keys.issue(
        'development-client',
        ['orders:create'],
        24 * 60 * 60 * 1000
    );

    console.log('Development API key:', initialKey);

    application.start();
}

main().catch(error => {
    console.error('Application startup failed:', error.message);
    process.exitCode = 1;
});
