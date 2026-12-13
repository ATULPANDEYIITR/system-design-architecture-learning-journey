#include <algorithm>
#include <cmath>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <queue>
#include <stdexcept>
#include <string>

using namespace std;

enum class Algorithm {
    TOKEN,
    LEAKY,
    SLIDING
};

class RateLimiter {
private:
    Algorithm algorithm;
    int64_t capacity;
    int64_t windowMs;
    long double rate;

    long double tokens;
    long double water;

    int64_t lastTimestamp;
    bool initialized;

    queue<int64_t> requests;

public:
    RateLimiter(
        Algorithm algorithm,
        int64_t capacity,
        int64_t windowMs,
        long double rate
    ) :
        algorithm(algorithm),
        capacity(capacity),
        windowMs(windowMs),
        rate(rate),
        tokens(static_cast<long double>(capacity)),
        water(0.0L),
        lastTimestamp(0),
        initialized(false)
    {
        if (capacity <= 0 || windowMs <= 0) {
            throw invalid_argument(
                "Capacity and window must be positive."
            );
        }

        if (!isfinite(rate) || rate <= 0.0L) {
            throw invalid_argument(
                "Rate must be finite and positive."
            );
        }
    }

    bool allow(int64_t timestamp) {
        if (timestamp < 0) {
            throw invalid_argument(
                "Timestamp cannot be negative."
            );
        }

        if (initialized && timestamp < lastTimestamp) {
            throw invalid_argument(
                "Timestamps must be non-decreasing."
            );
        }

        switch (algorithm) {
            case Algorithm::TOKEN:
                return tokenBucket(timestamp);

            case Algorithm::LEAKY:
                return leakyBucket(timestamp);

            case Algorithm::SLIDING:
                return slidingWindow(timestamp);
        }

        throw logic_error("Unknown algorithm.");
    }

private:
    void updateElapsed(int64_t timestamp) {
        lastTimestamp = timestamp;
        initialized = true;
    }

    bool tokenBucket(int64_t timestamp) {
        if (initialized) {
            int64_t elapsed = timestamp - lastTimestamp;

            long double refill =
                static_cast<long double>(elapsed) * rate / 1000.0L;

            tokens = min(
                static_cast<long double>(capacity),
                tokens + refill
            );
        }

        updateElapsed(timestamp);

        if (tokens >= 1.0L) {
            tokens -= 1.0L;
            return true;
        }

        return false;
    }

    bool leakyBucket(int64_t timestamp) {
        if (initialized) {
            int64_t elapsed = timestamp - lastTimestamp;

            long double leaked =
                static_cast<long double>(elapsed) * rate / 1000.0L;

            water = max(0.0L, water - leaked);
        }

        updateElapsed(timestamp);

        if (water + 1.0L <= static_cast<long double>(capacity)) {
            water += 1.0L;
            return true;
        }

        return false;
    }

    bool slidingWindow(int64_t timestamp) {
        // Saturating cutoff avoids signed integer underflow.
        int64_t cutoff =
            timestamp < windowMs
                ? -1
                : timestamp - windowMs;

        while (!requests.empty() && requests.front() <= cutoff) {
            requests.pop();
        }

        if (requests.size() >= static_cast<size_t>(capacity)) {
            updateElapsed(timestamp);
            return false;
        }

        requests.push(timestamp);
        updateElapsed(timestamp);

        return true;
    }
};

Algorithm parseAlgorithm(const string& value) {
    if (value == "token") {
        return Algorithm::TOKEN;
    }

    if (value == "leaky") {
        return Algorithm::LEAKY;
    }

    if (value == "sliding") {
        return Algorithm::SLIDING;
    }

    throw invalid_argument(
        "Algorithm must be token, leaky, or sliding."
    );
}

int64_t parsePositiveInteger(const string& value) {
    size_t position = 0;
    long long result = stoll(value, &position);

    if (position != value.size() || result <= 0) {
        throw invalid_argument(
            "Expected a positive integer."
        );
    }

    return result;
}

int main(int argc, char* argv[]) {
    try {
        if (argc != 5) {
            cerr
                << "Usage: ./rate_limiter <token|leaky|sliding> "
                << "<capacity> <window_ms> <rate>\n";

            return 1;
        }

        Algorithm algorithm = parseAlgorithm(argv[1]);

        int64_t capacity = parsePositiveInteger(argv[2]);
        int64_t windowMs = parsePositiveInteger(argv[3]);

        size_t position = 0;

        long double rate = stold(argv[4], &position);

        if (position != string(argv[4]).size()) {
            throw invalid_argument("Invalid rate.");
        }

        RateLimiter limiter(
            algorithm,
            capacity,
            windowMs,
            rate
        );

        cout << "Timestamp(ms),Decision\n";

        string line;
        int lineNumber = 0;

        while (getline(cin, line)) {
            lineNumber++;

            if (line.empty()) {
                continue;
            }

            size_t parsed = 0;

            int64_t timestamp = stoll(line, &parsed);

            if (parsed != line.size()) {
                throw invalid_argument(
                    "Invalid timestamp on line " +
                    to_string(lineNumber)
                );
            }

            bool accepted = limiter.allow(timestamp);

            cout
                << timestamp
                << ","
                << (accepted ? "ALLOW" : "DENY")
                << '\n';
        }

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
