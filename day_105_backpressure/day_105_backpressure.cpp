#include <algorithm>
#include <cstdint>
#include <exception>
#include <iomanip>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <string>

using namespace std;

struct Metrics {
    uint64_t accepted = 0;
    uint64_t processed = 0;
    uint64_t rejected = 0;
    uint64_t peakQueue = 0;
    uint64_t remaining = 0;
};

class BackpressureController {
private:
    uint64_t capacity;
    uint64_t serviceRate;
    uint64_t queue = 0;
    Metrics metrics;

    static uint64_t checkedAdd(uint64_t a, uint64_t b) {
        if (b > numeric_limits<uint64_t>::max() - a) {
            throw overflow_error("Metric counter overflow.");
        }
        return a + b;
    }

public:
    BackpressureController(
        uint64_t capacity,
        uint64_t serviceRate
    ) : capacity(capacity), serviceRate(serviceRate) {
        if (capacity == 0) {
            throw invalid_argument(
                "Queue capacity must be positive."
            );
        }
    }

    pair<uint64_t, uint64_t> submit(uint64_t incoming) {
        const uint64_t available = capacity - queue;

        const uint64_t accepted = min(incoming, available);
        const uint64_t rejected = incoming - accepted;

        queue += accepted;

        metrics.accepted = checkedAdd(
            metrics.accepted, accepted
        );

        metrics.rejected = checkedAdd(
            metrics.rejected, rejected
        );

        metrics.peakQueue = max(
            metrics.peakQueue, queue
        );

        return {accepted, rejected};
    }

    uint64_t process() {
        const uint64_t processed = min(
            queue, serviceRate
        );

        queue -= processed;

        metrics.processed = checkedAdd(
            metrics.processed, processed
        );

        return processed;
    }

    Metrics simulate(uint64_t arrivals, uint64_t ticks) {
        if (ticks == 0) {
            throw invalid_argument(
                "Ticks must be positive."
            );
        }

        cout << "\nBACKPRESSURE SIMULATION\n";
        cout << string(105, '=') << '\n';

        for (uint64_t tick = 1; tick <= ticks; ++tick) {
            auto [accepted, rejected] = submit(arrivals);

            const uint64_t processed = process();

            cout << "Tick " << setw(3) << tick
                 << " | Incoming: " << setw(5) << arrivals
                 << " | Accepted: " << setw(5) << accepted
                 << " | Processed: " << setw(5) << processed
                 << " | Rejected: " << setw(5) << rejected
                 << " | Queue: " << setw(5) << queue
                 << '\n';
        }

        metrics.remaining = queue;
        return metrics;
    }
};

uint64_t parseInteger(const string& value, const string& name) {
    if (value.empty() || value.front() == '-') {
        throw invalid_argument(
            "Invalid non-negative integer for " + name
        );
    }

    size_t position = 0;
    unsigned long long result;

    try {
        result = stoull(value, &position);
    } catch (const exception&) {
        throw invalid_argument(
            "Invalid integer for " + name
        );
    }

    if (position != value.size()) {
        throw invalid_argument(
            "Invalid integer for " + name
        );
    }

    return static_cast<uint64_t>(result);
}

int main(int argc, char* argv[]) {
    try {
        uint64_t arrivals = 15;
        uint64_t service = 10;
        uint64_t capacity = 20;
        uint64_t ticks = 10;

        for (int i = 1; i < argc; ++i) {
            string argument = argv[i];

            if (i + 1 >= argc) {
                throw invalid_argument(
                    "Missing argument value: " + argument
                );
            }

            uint64_t value = parseInteger(
                argv[++i], argument
            );

            if (argument == "--arrivals") {
                arrivals = value;
            } else if (argument == "--service") {
                service = value;
            } else if (argument == "--capacity") {
                capacity = value;
            } else if (argument == "--ticks") {
                ticks = value;
            } else {
                throw invalid_argument(
                    "Unknown argument: " + argument
                );
            }
        }

        if (capacity == 0 || ticks == 0) {
            throw invalid_argument(
                "Capacity and ticks must be positive."
            );
        }

        BackpressureController controller(
            capacity, service
        );

        Metrics result = controller.simulate(
            arrivals, ticks
        );

        uint64_t total = result.accepted + result.rejected;

        long double rejectionRate = total == 0
            ? 0.0L
            : static_cast<long double>(result.rejected)
                / total * 100.0L;

        cout << "\nFINAL RESULTS\n";
        cout << string(40, '=') << '\n';

        cout << "Total accepted : " << result.accepted << '\n';
        cout << "Total processed: " << result.processed << '\n';
        cout << "Total rejected : " << result.rejected << '\n';
        cout << "Peak queue     : " << result.peakQueue << '\n';
        cout << "Remaining work : " << result.remaining << '\n';

        cout << fixed << setprecision(2);
        cout << "Rejection rate : "
             << rejectionRate << "%\n";

        string status = result.rejected > 0
            ? "OVERLOADED"
            : result.remaining > 0
                ? "QUEUE PENDING"
                : "STABLE";

        cout << "Status         : " << status << '\n';
        cout << string(40, '=') << '\n';

        return 0;

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << '\n';
        return 1;
    }
}
