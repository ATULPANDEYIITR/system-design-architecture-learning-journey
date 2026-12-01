#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <functional>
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
#include <utility>
#include <vector>

/*
 * Security Architecture: Authentication and Authorization Engine
 *
 * C++17 implementation of:
 * - Identity and account lifecycle
 * - Authentication state
 * - Server-side sessions
 * - Opaque access and refresh credentials
 * - Token rotation and replay detection
 * - Reviewable authorization policies
 * - Protected API resources
 * - Session revocation
 *
 * Cryptographic boundary:
 * The demonstration uses generated random identifiers and simulated
 * credential fingerprints. It does not implement production cryptography.
 * Production password hashing, TLS and JWT signing must use vetted
 * cryptographic libraries and managed keys.
 */

using Clock = std::chrono::system_clock;

long long nowSeconds() {
    return std::chrono::duration_cast<std::chrono::seconds>(
        Clock::now().time_since_epoch()
    ).count();
}

std::string randomIdentifier(std::size_t length = 32) {
    static const std::string alphabet =
        "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        "abcdefghijklmnopqrstuvwxyz-_";

    static std::mt19937_64 engine(std::random_device{}());

    std::uniform_int_distribution<std::size_t> distribution(
        0, alphabet.size() - 1
    );

    std::string result;

    for (std::size_t i = 0; i < length; ++i) {
        result += alphabet[distribution(engine)];
    }

    return result;
}

class SecurityException : public std::runtime_error {
public:
    explicit SecurityException(const std::string& message)
        : std::runtime_error(message) {}
};

enum class AccountStatus {
    Active,
    Locked,
    Disabled
};

enum class TokenType {
    Access,
    Refresh
};

enum class SessionStatus {
    Active,
    Expired,
    Revoked
};

enum class AuthorizationResult {
    Allowed,
    Unauthenticated,
    Expired,
    InsufficientRole,
    DisabledAccount
};

struct Account {
    std::string id;
    std::string username;
    std::string credentialFingerprint;
    std::set<std::string> roles;
    AccountStatus status = AccountStatus::Active;
    int failedAttempts = 0;
};

struct Session {
    std::string id;
    std::string userId;
    long long createdAt;
    long long expiresAt;
    SessionStatus status = SessionStatus::Active;
};

struct Token {
    std::string id;
    std::string userId;
    std::string familyId;
    TokenType type;
    long long expiresAt;
    bool revoked = false;
};

struct ResourcePolicy {
    std::string resource;
    std::set<std::string> permittedRoles;
    bool authenticationRequired = true;
};

class AuthorizationEngine {
private:
    std::unordered_map<std::string, Account> accounts;
    std::unordered_map<std::string, Session> sessions;
    std::unordered_map<std::string, Token> tokens;

    std::set<std::string> compromisedFamilies;

    const int maximumFailures = 5;

    static bool validUsername(const std::string& username) {
        return username.size() >= 3 &&
               username.size() <= 64 &&
               std::all_of(
                   username.begin(),
                   username.end(),
                   [](unsigned char c) {
                       return std::isalnum(c) ||
                              c == '_' ||
                              c == '-' ||
                              c == '.';
                   }
               );
    }

    Account& findAccountById(const std::string& id) {
        auto it = std::find_if(
            accounts.begin(),
            accounts.end(),
            [&](const auto& entry) {
                return entry.second.id == id;
            }
        );

        if (it == accounts.end()) {
            throw SecurityException("Account not found");
        }

        return it->second;
    }

public:

    Account& registerAccount(
        const std::string& username,
        const std::string& passwordFingerprint,
        std::set<std::string> roles
    ) {
        if (!validUsername(username)) {
            throw SecurityException("Invalid username");
        }

        if (passwordFingerprint.size() < 32) {
            throw SecurityException("Invalid credential fingerprint");
        }

        if (roles.empty()) {
            throw SecurityException("Account requires at least one role");
        }

        if (accounts.count(username)) {
            throw SecurityException("Duplicate username");
        }

        Account account;

        account.id = randomIdentifier(20);
        account.username = username;
        account.credentialFingerprint = passwordFingerprint;
        account.roles = std::move(roles);

        auto result = accounts.emplace(username, std::move(account));

        return result.first->second;
    }

    Account& authenticate(
        const std::string& username,
        const std::string& passwordFingerprint
    ) {
        auto it = accounts.find(username);

        if (it == accounts.end()) {
            throw SecurityException("Invalid credentials");
        }

        Account& account = it->second;

        if (account.status != AccountStatus::Active) {
            throw SecurityException("Account unavailable");
        }

        if (account.failedAttempts >= maximumFailures) {
            account.status = AccountStatus::Locked;
            throw SecurityException("Account locked");
        }

        if (account.credentialFingerprint != passwordFingerprint) {
            ++account.failedAttempts;

            if (account.failedAttempts >= maximumFailures) {
                account.status = AccountStatus::Locked;
                revokeUserSessions(account.id);
            }

            throw SecurityException("Invalid credentials");
        }

        account.failedAttempts = 0;

        return account;
    }

    Session createSession(
        const Account& account,
        int lifetimeSeconds = 1800
    ) {
        if (account.status != AccountStatus::Active) {
            throw SecurityException("Account unavailable");
        }

        if (lifetimeSeconds < 60 || lifetimeSeconds > 86400) {
            throw SecurityException("Invalid session lifetime");
        }

        Session session;

        session.id = randomIdentifier(48);
        session.userId = account.id;
        session.createdAt = nowSeconds();
        session.expiresAt = session.createdAt + lifetimeSeconds;

        sessions.emplace(session.id, session);

        return session;
    }

    const Session& validateSession(const std::string& sessionId) {
        auto it = sessions.find(sessionId);

        if (it == sessions.end()) {
            throw SecurityException("Session not found");
        }

        Session& session = it->second;

        if (session.status == SessionStatus::Revoked) {
            throw SecurityException("Session revoked");
        }

        if (session.expiresAt <= nowSeconds()) {
            session.status = SessionStatus::Expired;
            throw SecurityException("Session expired");
        }

        Account& account = findAccountById(session.userId);

        if (account.status != AccountStatus::Active) {
            throw SecurityException("Account unavailable");
        }

        return session;
    }

    void revokeSession(const std::string& sessionId) {
        auto it = sessions.find(sessionId);

        if (it != sessions.end()) {
            it->second.status = SessionStatus::Revoked;
        }
    }

    void revokeUserSessions(const std::string& userId) {
        for (auto& [id, session] : sessions) {
            if (session.userId == userId) {
                session.status = SessionStatus::Revoked;
            }
        }
    }

    std::string issueToken(
        const Account& account,
        TokenType type,
        int lifetimeSeconds,
        const std::string& familyId = ""
    ) {
        if (account.status != AccountStatus::Active) {
            throw SecurityException("Account unavailable");
        }

        if (lifetimeSeconds <= 0 || lifetimeSeconds > 2592000) {
            throw SecurityException("Invalid token lifetime");
        }

        Token token;

        token.id = randomIdentifier(48);
        token.userId = account.id;
        token.familyId = familyId.empty()
            ? randomIdentifier(20)
            : familyId;
        token.type = type;
        token.expiresAt = nowSeconds() + lifetimeSeconds;

        const std::string credential = token.id;

        tokens.emplace(token.id, token);

        return credential;
    }

    const Token& validateToken(
        const std::string& credential,
        TokenType expectedType
    ) {
        auto it = tokens.find(credential);

        if (it == tokens.end()) {
            throw SecurityException("Unknown token");
        }

        const Token& token = it->second;

        if (
            token.revoked ||
            token.type != expectedType ||
            token.expiresAt <= nowSeconds() ||
            compromisedFamilies.count(token.familyId)
        ) {
            throw SecurityException("Invalid token");
        }

        const Account& account = findAccountById(token.userId);

        if (account.status != AccountStatus::Active) {
            throw SecurityException("Account unavailable");
        }

        return token;
    }

    std::pair<std::string, std::string> rotateRefreshToken(
        const std::string& refreshCredential
    ) {
        auto it = tokens.find(refreshCredential);

        if (it == tokens.end() || it->second.type != TokenType::Refresh) {
            throw SecurityException("Unknown refresh token");
        }

        Token& old = it->second;

        if (old.revoked) {
            compromisedFamilies.insert(old.familyId);

            for (auto& [id, token] : tokens) {
                if (token.familyId == old.familyId) {
                    token.revoked = true;
                }
            }

            throw SecurityException("Refresh token replay detected");
        }

        if (
            old.expiresAt <= nowSeconds() ||
            compromisedFamilies.count(old.familyId)
        ) {
            throw SecurityException("Refresh token expired");
        }

        const std::string userId = old.userId;
        const std::string family = old.familyId;

        Account& account = findAccountById(userId);

        if (account.status != AccountStatus::Active) {
            throw SecurityException("Account unavailable");
        }

        old.revoked = true;

        const std::string access = issueToken(
            account,
            TokenType::Access,
            900,
            family
        );

        const std::string refresh = issueToken(
            account,
            TokenType::Refresh,
            604800,
            family
        );

        return {access, refresh};
    }

    AuthorizationResult authorize(
        const std::optional<std::string>& sessionId,
        const ResourcePolicy& policy,
        const std::string& requiredRole
    ) {
        if (!sessionId.has_value()) {
            return policy.authenticationRequired
                ? AuthorizationResult::Unauthenticated
                : AuthorizationResult::Allowed;
        }

        try {
            const Session& session = validateSession(*sessionId);

            const Account& account = findAccountById(session.userId);

            if (account.status != AccountStatus::Active) {
                return AuthorizationResult::DisabledAccount;
            }

            if (
                !account.roles.count(requiredRole) ||
                !policy.permittedRoles.count(requiredRole)
            ) {
                return AuthorizationResult::InsufficientRole;
            }

            return AuthorizationResult::Allowed;

        } catch (const SecurityException& error) {
            const std::string message = error.what();

            if (message.find("expired") != std::string::npos) {
                return AuthorizationResult::Expired;
            }

            return AuthorizationResult::Unauthenticated;
        }
    }

    void printMetrics() const {
        std::cout << "\nSECURITY ENGINE METRICS\n";
        std::cout << "Accounts: " << accounts.size() << '\n';
        std::cout << "Sessions: " << sessions.size() << '\n';
        std::cout << "Tokens: " << tokens.size() << '\n';
        std::cout << "Compromised token families: "
                  << compromisedFamilies.size() << '\n';
    }
};

void require(bool condition, const std::string& message) {
    if (!condition) {
        throw std::runtime_error("TEST FAILED: " + message);
    }
}

int main() {
    try {
        AuthorizationEngine engine;

        Account& admin = engine.registerAccount(
            "security_admin",
            "DEMO_PASSWORD_FINGERPRINT_1234567890",
            {"user", "admin", "security"}
        );

        Account& authenticated = engine.authenticate(
            "security_admin",
            "DEMO_PASSWORD_FINGERPRINT_1234567890"
        );

        Session session = engine.createSession(authenticated);

        const Session& validated = engine.validateSession(session.id);

        require(
            validated.userId == admin.id,
            "Session user mismatch"
        );

        ResourcePolicy adminPolicy{
            "financial/reports",
            {"admin", "finance"},
            true
        };

        auto allowed = engine.authorize(
            session.id,
            adminPolicy,
            "admin"
        );

        require(
            allowed == AuthorizationResult::Allowed,
            "Admin access denied"
        );

        auto denied = engine.authorize(
            session.id,
            adminPolicy,
            "finance"
        );

        require(
            denied == AuthorizationResult::InsufficientRole,
            "Unauthorized finance access permitted"
        );

        const std::string refresh = engine.issueToken(
            authenticated,
            TokenType::Refresh,
            3600
        );

        auto rotated = engine.rotateRefreshToken(refresh);

        engine.validateToken(rotated.first, TokenType::Access);
        engine.validateToken(rotated.second, TokenType::Refresh);

        bool replayDetected = false;

        try {
            engine.rotateRefreshToken(refresh);
        } catch (const SecurityException&) {
            replayDetected = true;
        }

        require(replayDetected, "Refresh replay was not detected");

        bool compromisedTokenRejected = false;

        try {
            engine.validateToken(rotated.first, TokenType::Access);
        } catch (const SecurityException&) {
            compromisedTokenRejected = true;
        }

        require(
            compromisedTokenRejected,
            "Compromised token family remained usable"
        );

        engine.revokeSession(session.id);

        bool revokedSessionRejected = false;

        try {
            engine.validateSession(session.id);
        } catch (const SecurityException&) {
            revokedSessionRejected = true;
        }

        require(
            revokedSessionRejected,
            "Revoked session remained valid"
        );

        std::cout << "AUTHENTICATION ENGINE TESTS PASSED\n";
        std::cout << "Account registration: SUCCESS\n";
        std::cout << "Password authentication: SUCCESS\n";
        std::cout << "Session validation: SUCCESS\n";
        std::cout << "Role-based authorization: SUCCESS\n";
        std::cout << "Refresh-token rotation: SUCCESS\n";
        std::cout << "Replay detection: SUCCESS\n";
        std::cout << "Session revocation: SUCCESS\n";

        engine.printMetrics();

    } catch (const std::exception& error) {
        std::cerr << "Security engine failure: "
                  << error.what() << '\n';

        return 1;
    }

    return 0;
}
