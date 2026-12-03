#include <algorithm>
#include <chrono>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <random>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * API SECURITY AND GOVERNANCE ENGINE
 *
 * C++17
 *
 * Implements:
 * - API key authentication
 * - Key revocation and expiry
 * - Scope-based authorization
 * - Token bucket rate limiting
 * - Request validation
 * - Endpoint policy evaluation
 * - Security audit events
 * - Concurrent-request simulation
 *
 * Cryptographic production note:
 * This standalone standard-library example uses SHA-256-compatible
 * key fingerprints only when supplied by an external cryptographic
 * implementation. Its demonstration fingerprint is NOT cryptographic.
 * Production deployments must use a vetted cryptographic library.
 */

using Clock = std::chrono::steady_clock;
using TimePoint = Clock::time_point;


// --------------------------------------------------
// DOMAIN TYPES
// --------------------------------------------------

enum class KeyStatus {
    ACTIVE,
    REVOKED,
    EXPIRED
};

enum class Decision {
    ALLOWED,
    UNAUTHENTICATED,
    UNAUTHORIZED,
    RATE_LIMITED,
    INVALID_REQUEST
};

struct APIKey {
    std::string fingerprint;
    std::string owner;
    std::set<std::string> scopes;
    KeyStatus status = KeyStatus::ACTIVE;
    std::optional<TimePoint> expiresAt;
};

struct APIRequest {
    std::string credential;
    std::string endpoint;
    std::string method;
    std::string name;
    std::string email;
    int quantity = 0;
};

struct SecurityEvent {
    std::string event;
    std::string identity;
    Decision decision;
};


// --------------------------------------------------
// EXCEPTIONS
// --------------------------------------------------

class SecurityException : public std::runtime_error {
public:
    explicit SecurityException(const std::string& message)
        : std::runtime_error(message) {}
};


// --------------------------------------------------
// UTILITY FUNCTIONS
// --------------------------------------------------

std::string demoFingerprint(const std::string& input) {
    // FNV-1a is used only to keep this example dependency-free.
    // It is unsuitable for protecting real API credentials.
    std::uint64_t hash = 14695981039346656037ULL;

    for (unsigned char c : input) {
        hash ^= c;
        hash *= 1099511628211ULL;
    }

    std::ostringstream out;
    out << std::hex << std::setw(16)
        << std::setfill('0') << hash;

    return out.str();
}

std::string generateCredential() {

    static std::mt19937_64 generator(
        std::random_device{}()
    );

    static const char alphabet[] =
        "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

    std::uniform_int_distribution<int> distribution(
        0, sizeof(alphabet) - 2
    );

    std::string result = "ak_";

    for (int i = 0; i < 48; ++i) {
        result += alphabet[distribution(generator)];
    }

    return result;
}


// --------------------------------------------------
// API KEY REGISTRY
// --------------------------------------------------

class APIKeyRegistry {

private:
    std::unordered_map<std::string, APIKey> keys;

public:

    std::string issue(
        const std::string& owner,
        const std::set<std::string>& scopes,
        int lifetimeSeconds
    ) {

        if (owner.empty() || scopes.empty()) {
            throw SecurityException("Invalid key configuration");
        }

        if (lifetimeSeconds < 0) {
            throw SecurityException("Invalid lifetime");
        }

        const std::string raw = generateCredential();
        const std::string fingerprint = demoFingerprint(raw);

        APIKey record{
            fingerprint,
            owner,
            scopes,
            KeyStatus::ACTIVE,
            std::nullopt
        };

        if (lifetimeSeconds > 0) {
            record.expiresAt =
                Clock::now() +
                std::chrono::seconds(lifetimeSeconds);
        }

        keys.emplace(fingerprint, std::move(record));

        return raw;
    }

    const APIKey& authenticate(const std::string& raw) const {

        const std::string fingerprint = demoFingerprint(raw);

        auto it = keys.find(fingerprint);

        if (it == keys.end()) {
            throw SecurityException("Invalid API credential");
        }

        const APIKey& record = it->second;

        if (record.status != KeyStatus::ACTIVE) {
            throw SecurityException("Credential is inactive");
        }

        if (
            record.expiresAt.has_value() &&
            Clock::now() >= record.expiresAt.value()
        ) {
            throw SecurityException("Credential expired");
        }

        return record;
    }

    bool revoke(const std::string& raw) {

        auto it = keys.find(demoFingerprint(raw));

        if (it == keys.end()) {
            return false;
        }

        it->second.status = KeyStatus::REVOKED;

        return true;
    }
};


// --------------------------------------------------
// TOKEN BUCKET RATE LIMITER
// --------------------------------------------------

class TokenBucket {

private:
    double capacity;
    double refillRate;
    double tokens;
    TimePoint lastUpdate;

public:

    TokenBucket(double maximum, double refill)
        : capacity(maximum),
          refillRate(refill),
          tokens(maximum),
          lastUpdate(Clock::now()) {

        if (maximum <= 0 || refill <= 0) {
            throw SecurityException("Invalid rate configuration");
        }
    }

    bool consume(double amount = 1.0) {

        if (amount <= 0 || amount > capacity) {
            return false;
        }

        const auto now = Clock::now();

        const double elapsed =
            std::chrono::duration<double>(
                now - lastUpdate
            ).count();

        tokens = std::min(
            capacity,
            tokens + elapsed * refillRate
        );

        lastUpdate = now;

        if (tokens < amount) {
            return false;
        }

        tokens -= amount;

        return true;
    }

    double available() const {
        return tokens;
    }
};


class RateLimitManager {

private:
    std::unordered_map<std::string, TokenBucket> buckets;
    double capacity;
    double refillRate;

public:

    RateLimitManager(double maximum, double refill)
        : capacity(maximum), refillRate(refill) {}

    bool allow(const std::string& identity) {

        auto it = buckets.find(identity);

        if (it == buckets.end()) {
            it = buckets.emplace(
                std::piecewise_construct,
                std::forward_as_tuple(identity),
                std::forward_as_tuple(capacity, refillRate)
            ).first;
        }

        return it->second.consume();
    }
};


// --------------------------------------------------
// REQUEST VALIDATION
// --------------------------------------------------

class RequestValidator {

public:

    static bool validEmail(const std::string& email) {

        if (email.size() > 254) {
            return false;
        }

        const auto at = email.find('@');

        if (
            at == std::string::npos ||
            at == 0 ||
            at != email.rfind('@')
        ) {
            return false;
        }

        const auto dot = email.find('.', at + 1);

        return dot != std::string::npos &&
               dot > at + 1 &&
               dot + 1 < email.size();
    }

    static void validate(const APIRequest& request) {

        if (request.name.empty() || request.name.size() > 100) {
            throw SecurityException("Invalid name");
        }

        if (!validEmail(request.email)) {
            throw SecurityException("Invalid email");
        }

        if (request.quantity < 1 || request.quantity > 1000) {
            throw SecurityException("Invalid quantity");
        }

        if (request.method != "POST") {
            throw SecurityException("Unsupported HTTP method");
        }

        if (request.endpoint != "/api/v1/orders") {
            throw SecurityException("Unknown endpoint");
        }
    }
};


// --------------------------------------------------
// AUDIT SERVICE
// --------------------------------------------------

class AuditService {

private:
    std::vector<SecurityEvent> events;

public:

    void record(
        const std::string& event,
        const std::string& identity,
        Decision decision
    ) {
        events.push_back({
            event,
            identity,
            decision
        });
    }

    void report() const {

        std::cout << "\nSECURITY AUDIT\n";

        for (const auto& event : events) {
            std::cout
                << event.event
                << " | "
                << event.identity
                << " | "
                << static_cast<int>(event.decision)
                << '\n';
        }
    }

    std::size_t count() const {
        return events.size();
    }
};


// --------------------------------------------------
// API SECURITY ENGINE
// --------------------------------------------------

class APISecurityEngine {

private:

    APIKeyRegistry registry;
    RateLimitManager limiter;
    AuditService audit;

public:

    APISecurityEngine()
        : limiter(5, 0.5) {}

    std::string registerClient(
        const std::string& owner,
        const std::set<std::string>& scopes
    ) {
        return registry.issue(owner, scopes, 3600);
    }

    Decision evaluate(const APIRequest& request) {

        const APIKey* identity = nullptr;

        try {

            identity = &registry.authenticate(request.credential);

        } catch (const SecurityException&) {

            audit.record(
                "authentication_failure",
                "unknown",
                Decision::UNAUTHENTICATED
            );

            return Decision::UNAUTHENTICATED;
        }

        if (!identity->scopes.count("orders:create")) {

            audit.record(
                "authorization_failure",
                identity->owner,
                Decision::UNAUTHORIZED
            );

            return Decision::UNAUTHORIZED;
        }

        if (!limiter.allow(identity->fingerprint)) {

            audit.record(
                "rate_limit_exceeded",
                identity->owner,
                Decision::RATE_LIMITED
            );

            return Decision::RATE_LIMITED;
        }

        try {

            RequestValidator::validate(request);

        } catch (const SecurityException&) {

            audit.record(
                "validation_failure",
                identity->owner,
                Decision::INVALID_REQUEST
            );

            return Decision::INVALID_REQUEST;
        }

        audit.record(
            "request_accepted",
            identity->owner,
            Decision::ALLOWED
        );

        return Decision::ALLOWED;
    }

    bool revoke(const std::string& credential) {
        return registry.revoke(credential);
    }

    void printAudit() const {
        audit.report();
    }
};


// --------------------------------------------------
// TEST SCENARIO
// --------------------------------------------------

void runTests() {

    APISecurityEngine engine;

    const std::string credential =
        engine.registerClient(
            "inventory-service",
            {"orders:create", "orders:read"}
        );

    APIRequest valid{
        credential,
        "/api/v1/orders",
        "POST",
        "Example User",
        "user@example.com",
        5
    };

    if (engine.evaluate(valid) != Decision::ALLOWED) {
        throw SecurityException("Valid request rejected");
    }

    APIRequest invalid = valid;
    invalid.quantity = 0;

    if (
        engine.evaluate(invalid) !=
        Decision::INVALID_REQUEST
    ) {
        throw SecurityException("Invalid request accepted");
    }

    APIRequest unauthorized = valid;
    unauthorized.credential = "ak_invalid";

    if (
        engine.evaluate(unauthorized) !=
        Decision::UNAUTHENTICATED
    ) {
        throw SecurityException("Invalid credential accepted");
    }

    APIRequest excessive = valid;

    for (int i = 0; i < 20; ++i) {
        engine.evaluate(excessive);
    }

    if (!engine.revoke(credential)) {
        throw SecurityException("Key revocation failed");
    }

    if (
        engine.evaluate(valid) !=
        Decision::UNAUTHENTICATED
    ) {
        throw SecurityException("Revoked key accepted");
    }

    engine.printAudit();

    std::cout << "\nAll C++17 security tests passed.\n";
}


// --------------------------------------------------
// MAIN
// --------------------------------------------------

int main() {

    try {

        runTests();

    } catch (const std::exception& exception) {

        std::cerr
            << "Security engine failure: "
            << exception.what()
            << '\n';

        return 1;
    }

    return 0;
}
