import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.math.BigDecimal;
import java.util.ArrayDeque;
import java.util.Deque;

public class RateLimiter {

    enum Algorithm {
        TOKEN,
        LEAKY,
        SLIDING
    }

    private final Algorithm algorithm;
    private final long capacity;
    private final long windowMs;
    private final BigDecimal rate;

    private BigDecimal tokens;
    private BigDecimal water;

    private long lastTimestamp;
    private boolean initialized;

    private final Deque<Long> requests = new ArrayDeque<>();

    public RateLimiter(
        Algorithm algorithm,
        long capacity,
        long windowMs,
        BigDecimal rate
    ) {
        if (capacity <= 0 || windowMs <= 0) {
            throw new IllegalArgumentException(
                "Capacity and window must be positive."
            );
        }

        if (rate == null || rate.signum() <= 0) {
            throw new IllegalArgumentException(
                "Rate must be positive."
            );
        }

        this.algorithm = algorithm;
        this.capacity = capacity;
        this.windowMs = windowMs;
        this.rate = rate;

        this.tokens = BigDecimal.valueOf(capacity);
        this.water = BigDecimal.ZERO;
    }

    public boolean allow(long timestamp) {
        if (timestamp < 0) {
            throw new IllegalArgumentException(
                "Timestamp cannot be negative."
            );
        }

        if (initialized && timestamp < lastTimestamp) {
            throw new IllegalArgumentException(
                "Timestamps must be non-decreasing."
            );
        }

        return switch (algorithm) {
            case TOKEN -> tokenBucket(timestamp);
            case LEAKY -> leakyBucket(timestamp);
            case SLIDING -> slidingWindow(timestamp);
        };
    }

    private boolean tokenBucket(long timestamp) {
        if (initialized) {
            long elapsed = timestamp - lastTimestamp;

            BigDecimal refill = rate
                .multiply(BigDecimal.valueOf(elapsed))
                .divide(BigDecimal.valueOf(1000));

            tokens = tokens.add(refill)
                .min(BigDecimal.valueOf(capacity));
        }

        updateTimestamp(timestamp);

        if (tokens.compareTo(BigDecimal.ONE) >= 0) {
            tokens = tokens.subtract(BigDecimal.ONE);
            return true;
        }

        return false;
    }

    private boolean leakyBucket(long timestamp) {
        if (initialized) {
            long elapsed = timestamp - lastTimestamp;

            BigDecimal leaked = rate
                .multiply(BigDecimal.valueOf(elapsed))
                .divide(BigDecimal.valueOf(1000));

            water = water.subtract(leaked)
                .max(BigDecimal.ZERO);
        }

        updateTimestamp(timestamp);

        if (
            water.add(BigDecimal.ONE)
                .compareTo(BigDecimal.valueOf(capacity)) <= 0
        ) {
            water = water.add(BigDecimal.ONE);
            return true;
        }

        return false;
    }

    private boolean slidingWindow(long timestamp) {
        long cutoff = timestamp < windowMs
            ? -1
            : timestamp - windowMs;

        while (
            !requests.isEmpty() &&
            requests.peekFirst() <= cutoff
        ) {
            requests.removeFirst();
        }

        if (requests.size() >= capacity) {
            updateTimestamp(timestamp);
            return false;
        }

        requests.addLast(timestamp);
        updateTimestamp(timestamp);

        return true;
    }

    private void updateTimestamp(long timestamp) {
        lastTimestamp = timestamp;
        initialized = true;
    }

    private static Algorithm parseAlgorithm(String value) {
        return switch (value.toLowerCase()) {
            case "token" -> Algorithm.TOKEN;
            case "leaky" -> Algorithm.LEAKY;
            case "sliding" -> Algorithm.SLIDING;
            default -> throw new IllegalArgumentException(
                "Algorithm must be token, leaky, or sliding."
            );
        };
    }

    public static void main(String[] args) {
        if (args.length != 4) {
            System.err.println(
                "Usage: java RateLimiter <token|leaky|sliding> " +
                "<capacity> <window_ms> <rate>"
            );
            System.exit(1);
        }

        try {
            Algorithm algorithm = parseAlgorithm(args[0]);

            long capacity = Long.parseLong(args[1]);
            long windowMs = Long.parseLong(args[2]);
            BigDecimal rate = new BigDecimal(args[3]);

            RateLimiter limiter = new RateLimiter(
                algorithm,
                capacity,
                windowMs,
                rate
            );

            System.out.println("Timestamp(ms),Decision");

            try (
                BufferedReader reader = new BufferedReader(
                    new InputStreamReader(System.in)
                )
            ) {
                String line;
                int lineNumber = 0;

                while ((line = reader.readLine()) != null) {
                    lineNumber++;

                    if (line.isBlank()) {
                        continue;
                    }

                    long timestamp;

                    try {
                        if (!line.matches("0|[1-9][0-9]*")) {
                            throw new NumberFormatException();
                        }

                        timestamp = Long.parseLong(line);
                    } catch (NumberFormatException exception) {
                        throw new IllegalArgumentException(
                            "Invalid timestamp on line " + lineNumber
                        );
                    }

                    boolean accepted = limiter.allow(timestamp);

                    System.out.println(
                        timestamp + "," +
                        (accepted ? "ALLOW" : "DENY")
                    );
                }
            }

        } catch (IOException | IllegalArgumentException exception) {
            System.err.println("Error: " + exception.getMessage());
            System.exit(1);
        }
    }
}
