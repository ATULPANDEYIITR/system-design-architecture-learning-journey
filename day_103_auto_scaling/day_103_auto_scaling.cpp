#include <algorithm>
#include <cmath>
#include <exception>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>

using namespace std;

/*
 * Horizontal Auto Scaling and Elasticity Simulator
 * Standard: C++17
 */

class AutoScaler {
private:
    static constexpr double CPU_TARGET = 70.0;
    static constexpr double SCALE_OUT_CPU = 75.0;
    static constexpr double SCALE_IN_CPU = 30.0;

    static constexpr int QUEUE_TARGET = 20;
    static constexpr int SCALE_IN_QUEUE = 10;

    int minReplicas;
    int maxReplicas;
    int maxStep;

    struct Result {
        int current;
        int desired;
        string action;
        string reason;
        double projectedCpu;
    };

    static int calculateRequired(
        int current,
        double cpu,
        int queue
    ) {
        const int cpuRequired = static_cast<int>(
            ceil(current * cpu / CPU_TARGET)
        );

        const int queueRequired = static_cast<int>(
            ceil(static_cast<double>(queue) / QUEUE_TARGET)
        );

        return max({1, cpuRequired, queueRequired});
    }

public:
    AutoScaler(int minimum, int maximum, int step)
        : minReplicas(minimum),
          maxReplicas(maximum),
          maxStep(step) {

        if (minimum < 1) {
            throw invalid_argument(
                "Minimum replicas must be at least 1."
            );
        }

        if (maximum < minimum) {
            throw invalid_argument(
                "Maximum replicas cannot be below minimum."
            );
        }

        if (step < 1) {
            throw invalid_argument(
                "Scaling step must be at least 1."
            );
        }
    }

    Result evaluate(
        int current,
        double cpu,
        int queue,
        bool cooldownElapsed
    ) const {

        if (current < minReplicas || current > maxReplicas) {
            throw invalid_argument(
                "Current replicas are outside configured limits."
            );
        }

        if (!isfinite(cpu) || cpu < 0.0 || cpu > 100.0) {
            throw invalid_argument(
                "CPU utilization must be between 0 and 100."
            );
        }

        if (queue < 0) {
            throw invalid_argument(
                "Queue depth cannot be negative."
            );
        }

        int required = calculateRequired(current, cpu, queue);

        required = min(required, maxReplicas);
        required = max(required, minReplicas);

        const bool scaleOut =
            cpu >= SCALE_OUT_CPU ||
            queue > current * QUEUE_TARGET;

        const bool scaleIn =
            cpu <= SCALE_IN_CPU &&
            queue < current * SCALE_IN_QUEUE;

        int desired = current;
        string action = "HOLD";
        string reason =
            "Workload is within the scaling hysteresis range.";

        if (scaleOut && current < maxReplicas) {
            desired = min({
                required,
                current + maxStep,
                maxReplicas
            });

            if (desired > current) {
                action = "SCALE_OUT";
                reason =
                    "High CPU utilization or excessive queue depth.";
            } else {
                reason = "Calculated demand is already satisfied.";
            }

        } else if (scaleIn && cooldownElapsed) {
            desired = max({
                required,
                current - maxStep,
                minReplicas
            });

            if (desired < current) {
                action = "SCALE_IN";
                reason = "Low CPU utilization and low queue depth.";
            } else {
                reason = "Minimum capacity or calculated demand reached.";
            }

        } else if (scaleIn && !cooldownElapsed) {
            reason = "Scale-in cooldown period has not elapsed.";

        } else if (scaleOut) {
            reason = "Maximum replica capacity reached.";
        }

        const double projectedCpu =
            cpu * current / desired;

        return {
            current,
            desired,
            action,
            reason,
            projectedCpu
        };
    }
};

int main(int argc, char* argv[]) {
    try {
        int current = -1;
        int queue = -1;
        int minimum = 2;
        int maximum = 20;
        int step = 3;

        double cpu = -1.0;
        bool cooldown = false;

        for (int i = 1; i < argc; ++i) {
            string option = argv[i];

            if (i + 1 >= argc) {
                throw invalid_argument(
                    "Missing value for " + option
                );
            }

            string value = argv[++i];

            if (option == "--current") {
                size_t pos = 0;
                current = stoi(value, &pos);
                if (pos != value.size()) {
                    throw invalid_argument("Invalid current value.");
                }
            } else if (option == "--cpu") {
                size_t pos = 0;
                cpu = stod(value, &pos);
                if (pos != value.size()) {
                    throw invalid_argument("Invalid CPU value.");
                }
            } else if (option == "--queue") {
                size_t pos = 0;
                queue = stoi(value, &pos);
                if (pos != value.size()) {
                    throw invalid_argument("Invalid queue value.");
                }
            } else if (option == "--min") {
                size_t pos = 0;
                minimum = stoi(value, &pos);
                if (pos != value.size()) {
                    throw invalid_argument("Invalid minimum.");
                }
            } else if (option == "--max") {
                size_t pos = 0;
                maximum = stoi(value, &pos);
                if (pos != value.size()) {
                    throw invalid_argument("Invalid maximum.");
                }
            } else if (option == "--step") {
                size_t pos = 0;
                step = stoi(value, &pos);
                if (pos != value.size()) {
                    throw invalid_argument("Invalid step.");
                }
            } else if (option == "--cooldown") {
                if (value == "true") {
                    cooldown = true;
                } else if (value == "false") {
                    cooldown = false;
                } else {
                    throw invalid_argument(
                        "Cooldown must be true or false."
                    );
                }
            } else {
                throw invalid_argument(
                    "Unknown option: " + option
                );
            }
        }

        if (current < 0 || queue < 0 || cpu < 0.0) {
            throw invalid_argument(
                "Required options: --current, --cpu, --queue."
            );
        }

        AutoScaler scaler(minimum, maximum, step);

        const auto result = scaler.evaluate(
            current,
            cpu,
            queue,
            cooldown
        );

        cout << fixed << setprecision(2);

        cout << "\nHORIZONTAL AUTO SCALING REPORT\n";
        cout << "========================================\n";
        cout << "Current replicas : " << result.current << '\n';
        cout << "Desired replicas : " << result.desired << '\n';
        cout << "Scaling action   : " << result.action << '\n';
        cout << "Reason           : " << result.reason << '\n';
        cout << "Projected CPU    : "
             << result.projectedCpu << "%\n";
        cout << "========================================\n";

        return 0;

    } catch (const exception& error) {
        cerr << "Input error: " << error.what() << '\n';
        return 1;
    }
}
