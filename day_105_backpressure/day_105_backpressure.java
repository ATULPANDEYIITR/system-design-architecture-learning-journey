import java.util.HashMap;
import java.util.Map;

public class BackpressureSimulator {

    static class Metrics {
        long accepted;
        long processed;
        long rejected;
        long peakQueue;
        long remaining;
    }

    static class BackpressureController {

        private final long capacity;
        private final long serviceRate;
        private long queue = 0;

        private final Metrics metrics = new Metrics();

        BackpressureController(long capacity, long serviceRate) {
            if (capacity <= 0) {
                throw new IllegalArgumentException(
                    "Capacity must be positive."
                );
            }

            if (serviceRate < 0) {
                throw new IllegalArgumentException(
                    "Service rate cannot be negative."
                );
            }

            this.capacity = capacity;
            this.serviceRate = serviceRate;
        }

        private void addMetric(
            long current,
            long increment,
            String name
        ) {
            try {
                Math.addExact(current, increment);
            } catch (ArithmeticException exception) {
                throw new ArithmeticException(
                    name + " counter overflow."
                );
            }
        }

        long[] submit(long incoming) {
            if (incoming < 0) {
                throw new IllegalArgumentException(
                    "Incoming workload cannot be negative."
                );
            }

            long available = capacity - queue;
            long accepted = Math.min(incoming, available);
            long rejected = incoming - accepted;

            queue += accepted;

            addMetric(
                metrics.accepted, accepted, "Accepted"
            );

            addMetric(
                metrics.rejected, rejected, "Rejected"
            );

            metrics.accepted += accepted;
            metrics.rejected += rejected;

            metrics.peakQueue = Math.max(
                metrics.peakQueue, queue
            );

            return new long[]{accepted, rejected};
        }

        long process() {
            long processed = Math.min(
                queue, serviceRate
            );

            addMetric(
                metrics.processed, processed, "Processed"
            );

            queue -= processed;
            metrics.processed += processed;

            return processed;
        }

        Metrics simulate(long arrivals, long ticks) {
            if (arrivals < 0 || ticks <= 0) {
                throw new IllegalArgumentException(
                    "Arrivals must be non-negative and ticks positive."
                );
            }

            System.out.println("\nBACKPRESSURE SIMULATION");
            System.out.println("=".repeat(105));

            for (long tick = 1; tick <= ticks; tick++) {
                long[] admission = submit(arrivals);
                long processed = process();

                System.out.printf(
                    "Tick %3d | Incoming: %5d | Accepted: %5d"
                    + " | Processed: %5d | Rejected: %5d"
                    + " | Queue: %5d%n",
                    tick,
                    arrivals,
                    admission[0],
                    processed,
                    admission[1],
                    queue
                );
            }

            metrics.remaining = queue;
            return metrics;
        }
    }

    private static long parseNonNegative(
        String value,
        String name
    ) {
        try {
            if (!value.matches("\\d+")) {
                throw new NumberFormatException();
            }

            return Long.parseLong(value);

        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException(
                "Invalid non-negative integer for " + name
            );
        }
    }

    private static Map<String, Long> parseArguments(
        String[] args
    ) {
        Map<String, Long> config = new HashMap<>();

        config.put("--arrivals", 15L);
        config.put("--service", 10L);
        config.put("--capacity", 20L);
        config.put("--ticks", 10L);

        for (int i = 0; i < args.length; i++) {
            String key = args[i];

            if (!config.containsKey(key)) {
                throw new IllegalArgumentException(
                    "Unknown argument: " + key
                );
            }

            if (i + 1 >= args.length) {
                throw new IllegalArgumentException(
                    "Missing value for " + key
                );
            }

            config.put(
                key,
                parseNonNegative(args[++i], key)
            );
        }

        return config;
    }

    public static void main(String[] args) {
        try {
            Map<String, Long> config = parseArguments(args);

            long arrivals = config.get("--arrivals");
            long service = config.get("--service");
            long capacity = config.get("--capacity");
            long ticks = config.get("--ticks");

            if (capacity <= 0 || ticks <= 0) {
                throw new IllegalArgumentException(
                    "Capacity and ticks must be positive."
                );
            }

            BackpressureController controller =
                new BackpressureController(
                    capacity,
                    service
                );

            Metrics result = controller.simulate(
                arrivals,
                ticks
            );

            long total = Math.addExact(
                result.accepted,
                result.rejected
            );

            double rejectionRate = total == 0
                ? 0.0
                : (double) result.rejected / total * 100.0;

            String status = result.rejected > 0
                ? "OVERLOADED"
                : result.remaining > 0
                    ? "QUEUE PENDING"
                    : "STABLE";

            System.out.println("\nFINAL RESULTS");
            System.out.println("=".repeat(40));

            System.out.println(
                "Total accepted : " + result.accepted
            );

            System.out.println(
                "Total processed: " + result.processed
            );

            System.out.println(
                "Total rejected : " + result.rejected
            );

            System.out.println(
                "Peak queue     : " + result.peakQueue
            );

            System.out.println(
                "Remaining work : " + result.remaining
            );

            System.out.printf(
                "Rejection rate : %.2f%%%n",
                rejectionRate
            );

            System.out.println("Status         : " + status);
            System.out.println("=".repeat(40));

        } catch (Exception exception) {
            System.err.println(
                "Error: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
