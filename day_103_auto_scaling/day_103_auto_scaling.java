import java.util.HashMap;
import java.util.Map;

/**
 * Horizontal Auto Scaling and Elasticity Simulator.
 *
 * Java version: 17
 *
 * Evaluates CPU utilization and queue depth to determine
 * horizontal scaling decisions.
 */
public class AutoScaler {

    private static final double CPU_TARGET = 70.0;
    private static final double SCALE_OUT_CPU = 75.0;
    private static final double SCALE_IN_CPU = 30.0;

    private static final int QUEUE_TARGET = 20;
    private static final int SCALE_IN_QUEUE = 10;

    private final int minReplicas;
    private final int maxReplicas;
    private final int maxStep;

    public record ScalingResult(
        int currentReplicas,
        int desiredReplicas,
        String action,
        String reason,
        double projectedCpu
    ) {}

    public AutoScaler(
        int minReplicas,
        int maxReplicas,
        int maxStep
    ) {

        if (minReplicas < 1) {
            throw new IllegalArgumentException(
                "Minimum replicas must be at least 1."
            );
        }

        if (maxReplicas < minReplicas) {
            throw new IllegalArgumentException(
                "Maximum replicas cannot be below minimum."
            );
        }

        if (maxStep < 1) {
            throw new IllegalArgumentException(
                "Scaling step must be at least 1."
            );
        }

        this.minReplicas = minReplicas;
        this.maxReplicas = maxReplicas;
        this.maxStep = maxStep;
    }

    public ScalingResult evaluate(
        int current,
        double cpu,
        int queue,
        boolean cooldownElapsed
    ) {

        if (current < minReplicas || current > maxReplicas) {
            throw new IllegalArgumentException(
                "Current replicas are outside configured limits."
            );
        }

        if (!Double.isFinite(cpu) || cpu < 0 || cpu > 100) {
            throw new IllegalArgumentException(
                "CPU utilization must be between 0 and 100."
            );
        }

        if (queue < 0) {
            throw new IllegalArgumentException(
                "Queue depth cannot be negative."
            );
        }

        int cpuRequired = (int) Math.ceil(
            current * cpu / CPU_TARGET
        );

        int queueRequired = (int) Math.ceil(
            queue / (double) QUEUE_TARGET
        );

        int required = Math.max(
            minReplicas,
            Math.max(cpuRequired, queueRequired)
        );

        required = Math.min(required, maxReplicas);

        boolean scaleOut =
            cpu >= SCALE_OUT_CPU ||
            queue > current * QUEUE_TARGET;

        boolean scaleIn =
            cpu <= SCALE_IN_CPU &&
            queue < current * SCALE_IN_QUEUE;

        int desired = current;

        String action = "HOLD";

        String reason =
            "Workload is within the scaling hysteresis range.";

        if (scaleOut && current < maxReplicas) {

            desired = Math.min(
                required,
                Math.min(current + maxStep, maxReplicas)
            );

            if (desired > current) {
                action = "SCALE_OUT";
                reason =
                    "High CPU utilization or excessive queue depth.";
            } else {
                reason = "Calculated demand is already satisfied.";
            }

        } else if (scaleIn && cooldownElapsed) {

            desired = Math.max(
                required,
                Math.max(current - maxStep, minReplicas)
            );

            if (desired < current) {
                action = "SCALE_IN";
                reason =
                    "Low CPU utilization and low queue depth.";
            } else {
                reason =
                    "Minimum capacity or calculated demand reached.";
            }

        } else if (scaleIn) {

            reason = "Scale-in cooldown period has not elapsed.";

        } else if (scaleOut) {

            reason = "Maximum replica capacity reached.";
        }

        double projectedCpu =
            cpu * current / desired;

        return new ScalingResult(
            current,
            desired,
            action,
            reason,
            projectedCpu
        );
    }

    private static Map<String, String> parseArguments(
        String[] args
    ) {

        Map<String, String> values = new HashMap<>();

        for (int i = 0; i < args.length; i++) {

            String key = args[i];

            if (!key.startsWith("--")) {
                throw new IllegalArgumentException(
                    "Invalid argument: " + key
                );
            }

            if (i + 1 >= args.length) {
                throw new IllegalArgumentException(
                    "Missing value for " + key
                );
            }

            String name = key.substring(2);

            if (!switch (name) {
                case "current", "cpu", "queue",
                     "min", "max", "step", "cooldown" -> true;
                default -> false;
            }) {
                throw new IllegalArgumentException(
                    "Unknown option: " + name
                );
            }

            if (values.putIfAbsent(name, args[++i]) != null) {
                throw new IllegalArgumentException(
                    "Duplicate option: " + name
                );
            }
        }

        return values;
    }

    private static int getInteger(
        Map<String, String> values,
        String key,
        int defaultValue
    ) {

        String value = values.get(key);

        if (value == null) {
            return defaultValue;
        }

        try {
            return Integer.parseInt(value);
        } catch (NumberFormatException exception) {
            throw new IllegalArgumentException(
                key + " must be a valid integer."
            );
        }
    }

    public static void main(String[] args) {

        try {
            Map<String, String> values = parseArguments(args);

            if (!values.containsKey("current") ||
                !values.containsKey("cpu") ||
                !values.containsKey("queue")) {

                throw new IllegalArgumentException(
                    "Required options: --current, --cpu, --queue."
                );
            }

            double cpu = Double.parseDouble(values.get("cpu"));

            boolean cooldown = Boolean.parseBoolean(
                values.getOrDefault("cooldown", "false")
            );

            if (!values.getOrDefault("cooldown", "false")
                .equals("true") &&
                !values.getOrDefault("cooldown", "false")
                .equals("false")) {

                throw new IllegalArgumentException(
                    "Cooldown must be true or false."
                );
            }

            AutoScaler scaler = new AutoScaler(
                getInteger(values, "min", 2),
                getInteger(values, "max", 20),
                getInteger(values, "step", 3)
            );

            ScalingResult result = scaler.evaluate(
                getInteger(values, "current", 0),
                cpu,
                getInteger(values, "queue", 0),
                cooldown
            );

            System.out.println(
                "\nHORIZONTAL AUTO SCALING REPORT"
            );

            System.out.println(
                "========================================"
            );

            System.out.println(
                "Current replicas : " + result.currentReplicas()
            );

            System.out.println(
                "Desired replicas : " + result.desiredReplicas()
            );

            System.out.println(
                "Scaling action   : " + result.action()
            );

            System.out.println(
                "Reason           : " + result.reason()
            );

            System.out.printf(
                "Projected CPU    : %.2f%%%n",
                result.projectedCpu()
            );

            System.out.println(
                "========================================"
            );

        } catch (IllegalArgumentException exception) {

            System.err.println(
                "Input error: " + exception.getMessage()
            );

            System.exit(1);

        } catch (NumberFormatException exception) {

            System.err.println(
                "Input error: Invalid numeric input."
            );

            System.exit(1);
        }
    }
}
