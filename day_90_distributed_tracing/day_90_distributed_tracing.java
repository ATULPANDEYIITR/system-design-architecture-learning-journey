import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

/*
 * Enterprise Distributed Tracing System
 *
 * Java 17 implementation.
 *
 * Includes:
 * - Immutable trace contexts
 * - W3C Trace Context propagation
 * - Span lifecycle management
 * - Service-level instrumentation
 * - Parent-child relationships
 * - Error and event recording
 * - Sampling policies
 * - Thread-local execution context
 * - Trace aggregation and JSON export
 */

public class DistributedTracing {

    enum SpanStatus {
        UNSET,
        OK,
        ERROR
    }

    record SpanContext(
        String traceId,
        String spanId,
        int traceFlags,
        boolean remote
    ) {
        SpanContext {
            Objects.requireNonNull(traceId);
            Objects.requireNonNull(spanId);

            if (!traceId.matches("[0-9a-f]{32}") ||
                traceId.equals("0".repeat(32))) {
                throw new IllegalArgumentException("Invalid trace ID");
            }

            if (!spanId.matches("[0-9a-f]{16}") ||
                spanId.equals("0".repeat(16))) {
                throw new IllegalArgumentException("Invalid span ID");
            }

            if (traceFlags < 0 || traceFlags > 255) {
                throw new IllegalArgumentException("Invalid trace flags");
            }
        }

        String toTraceparent() {
            return String.format(
                "00-%s-%s-%02x",
                traceId,
                spanId,
                traceFlags
            );
        }

        static SpanContext fromTraceparent(String header) {
            Pattern pattern = Pattern.compile(
                "^00-([0-9a-f]{32})-([0-9a-f]{16})-([0-9a-f]{2})$"
            );

            Matcher matcher = pattern.matcher(
                header == null ? "" : header.toLowerCase()
            );

            if (!matcher.matches()) {
                throw new IllegalArgumentException(
                    "Malformed traceparent"
                );
            }

            return new SpanContext(
                matcher.group(1),
                matcher.group(2),
                Integer.parseInt(matcher.group(3), 16),
                true
            );
        }
    }

    record SpanEvent(
        String name,
        Instant timestamp,
        Map<String, String> attributes
    ) {}

    interface SamplingPolicy {
        boolean shouldSample();
    }

    static final class ProbabilitySampler
        implements SamplingPolicy {

        private final double probability;
        private final SecureRandom random = new SecureRandom();

        ProbabilitySampler(double probability) {
            if (probability < 0 || probability > 1 ||
                !Double.isFinite(probability)) {
                throw new IllegalArgumentException(
                    "Invalid sampling probability"
                );
            }

            this.probability = probability;
        }

        @Override
        public boolean shouldSample() {
            return random.nextDouble() < probability;
        }
    }

    static final class Span {

        private final String name;
        private final SpanContext context;
        private final String parentSpanId;
        private final long startNanos = System.nanoTime();

        private volatile long endNanos = -1;

        private SpanStatus status = SpanStatus.UNSET;
        private String errorMessage;

        private final Map<String, String> attributes =
            new java.util.concurrent.ConcurrentHashMap<>();

        private final List<SpanEvent> events =
            new CopyOnWriteArrayList<>();

        private final AtomicBoolean ended = new AtomicBoolean(false);

        Span(
            String name,
            SpanContext context,
            String parentSpanId
        ) {
            if (name == null || name.isBlank() || name.length() > 128) {
                throw new IllegalArgumentException("Invalid span name");
            }

            this.name = name;
            this.context = Objects.requireNonNull(context);
            this.parentSpanId = parentSpanId;
        }

        void setAttribute(String key, String value) {
            if (key == null || key.isBlank() || key.length() > 128) {
                throw new IllegalArgumentException("Invalid attribute key");
            }

            if (value == null || value.length() > 1024) {
                throw new IllegalArgumentException("Invalid attribute value");
            }

            if (ended.get()) {
                throw new IllegalStateException("Span already ended");
            }

            attributes.put(key, value);
        }

        void addEvent(String name) {
            if (ended.get()) {
                throw new IllegalStateException("Span already ended");
            }

            events.add(new SpanEvent(
                name,
                Instant.now(),
                Map.of()
            ));
        }

        void recordException(Exception exception) {
            status = SpanStatus.ERROR;

            errorMessage = exception.getMessage() == null
                ? exception.getClass().getSimpleName()
                : exception.getMessage().substring(
                    0,
                    Math.min(512, exception.getMessage().length())
                );

            events.add(new SpanEvent(
                "exception",
                Instant.now(),
                Map.of(
                    "exception.type",
                    exception.getClass().getName()
                )
            ));
        }

        void finish() {
            if (!ended.compareAndSet(false, true)) {
                throw new IllegalStateException("Span ended twice");
            }

            endNanos = System.nanoTime();

            if (status == SpanStatus.UNSET) {
                status = SpanStatus.OK;
            }
        }

        double durationMillis() {
            if (!ended.get()) {
                throw new IllegalStateException("Span is active");
            }

            return (endNanos - startNanos) / 1_000_000.0;
        }

        String name() {
            return name;
        }

        SpanContext context() {
            return context;
        }

        String parentSpanId() {
            return parentSpanId;
        }

        SpanStatus status() {
            return status;
        }

        Map<String, String> attributes() {
            return Collections.unmodifiableMap(attributes);
        }

        List<SpanEvent> events() {
            return List.copyOf(events);
        }

        String errorMessage() {
            return errorMessage;
        }

        boolean ended() {
            return ended.get();
        }
    }

    static final class TraceExporter {

        private final List<Span> spans =
            new CopyOnWriteArrayList<>();

        void export(Span span) {
            if (!span.ended()) {
                throw new IllegalArgumentException(
                    "Cannot export an active span"
                );
            }

            spans.add(span);
        }

        List<Span> getSpans() {
            return List.copyOf(spans);
        }

        List<Span> findTrace(String traceId) {
            return spans.stream()
                .filter(s -> s.context().traceId().equals(traceId))
                .toList();
        }

        void save(Path file) throws IOException {
            String json = spans.stream()
                .map(TraceExporter::toJson)
                .collect(Collectors.joining(
                    ",\n",
                    "[\n",
                    "\n]\n"
                ));

            Path temporary = file.resolveSibling(
                file.getFileName() + ".tmp"
            );

            Files.writeString(
                temporary,
                json,
                StandardCharsets.UTF_8
            );

            try {
                Files.move(
                    temporary,
                    file,
                    java.nio.file.StandardCopyOption.REPLACE_EXISTING,
                    java.nio.file.StandardCopyOption.ATOMIC_MOVE
                );
            } catch (IOException exception) {
                Files.move(
                    temporary,
                    file,
                    java.nio.file.StandardCopyOption.REPLACE_EXISTING
                );
            }
        }

        private static String escape(String value) {
            return value.replace("\\", "\\\\")
                .replace("\"", "\\\"")
                .replace("\n", "\\n")
                .replace("\r", "\\r");
        }

        private static String toJson(Span span) {
            String attributes = span.attributes().entrySet()
                .stream()
                .map(e -> "\"" + escape(e.getKey()) + "\":\"" +
                    escape(e.getValue()) + "\"")
                .collect(Collectors.joining(","));

            return """
                {
                  "trace_id": "%s",
                  "span_id": "%s",
                  "parent_span_id": %s,
                  "name": "%s",
                  "duration_ms": %.4f,
                  "status": "%s",
                  "attributes": {%s},
                  "error": %s
                }
                """.formatted(
                    span.context().traceId(),
                    span.context().spanId(),
                    span.parentSpanId() == null
                        ? "null"
                        : "\"" + span.parentSpanId() + "\"",
                    escape(span.name()),
                    span.durationMillis(),
                    span.status(),
                    attributes,
                    span.errorMessage() == null
                        ? "null"
                        : "\"" + escape(span.errorMessage()) + "\""
                );
        }
    }

    static final class Tracer {

        private final String serviceName;
        private final SamplingPolicy sampler;
        private final TraceExporter exporter;

        private final ThreadLocal<List<Span>> activeSpans =
            ThreadLocal.withInitial(ArrayList::new);

        Tracer(
            String serviceName,
            SamplingPolicy sampler,
            TraceExporter exporter
        ) {
            this.serviceName = Objects.requireNonNull(serviceName);
            this.sampler = Objects.requireNonNull(sampler);
            this.exporter = Objects.requireNonNull(exporter);
        }

        Span currentSpan() {
            List<Span> stack = activeSpans.get();

            return stack.isEmpty()
                ? null
                : stack.get(stack.size() - 1);
        }

        SpanContext extract(String header) {
            return SpanContext.fromTraceparent(header);
        }

        String inject(Span span) {
            return span.context().toTraceparent();
        }

        <T> T inSpan(
            String name,
            SpanContext externalParent,
            Callable<T> operation
        ) throws Exception {

            List<Span> stack = activeSpans.get();
            Span parent = stack.isEmpty()
                ? null
                : stack.get(stack.size() - 1);

            if (parent != null && externalParent != null) {
                throw new IllegalStateException(
                    "External parent cannot override active context"
                );
            }

            SpanContext parentContext = parent != null
                ? parent.context()
                : externalParent;

            SpanContext context;

            if (parentContext == null) {
                if (!sampler.shouldSample()) {
                    return operation.call();
                }

                context = new SpanContext(
                    UUID.randomUUID().toString().replace("-", ""),
                    randomSpanId(),
                    1,
                    false
                );
            } else {
                context = new SpanContext(
                    parentContext.traceId(),
                    randomSpanId(),
                    parentContext.traceFlags(),
                    false
                );
            }

            if ((context.traceFlags() & 1) == 0) {
                return operation.call();
            }

            Span span = new Span(
                name,
                context,
                parent == null
                    ? parentContext == null
                        ? null
                        : parentContext.spanId()
                    : parent.context().spanId()
            );

            span.setAttribute("service.name", serviceName);

            stack.add(span);

            try {
                T result = operation.call();

                return result;
            } catch (Exception exception) {
                span.recordException(exception);
                throw exception;
            } finally {
                Span removed = stack.remove(stack.size() - 1);

                if (removed != span) {
                    throw new IllegalStateException(
                        "Span stack corruption"
                    );
                }

                span.finish();
                exporter.export(span);

                if (stack.isEmpty()) {
                    activeSpans.remove();
                }
            }
        }

        private static String randomSpanId() {
            return String.format(
                "%016x",
                new SecureRandom().nextLong()
            );
        }
    }

    static final class InventoryService {
        private final Tracer tracer;

        InventoryService(Tracer tracer) {
            this.tracer = tracer;
        }

        void reserve(String orderId) throws Exception {
            tracer.inSpan(
                "inventory.reserve",
                null,
                () -> {
                    Span span = tracer.currentSpan();

                    span.setAttribute("order.id", orderId);
                    span.addEvent("inventory.validation");

                    TimeUnit.MILLISECONDS.sleep(12);

                    span.addEvent("inventory.reserved");

                    return null;
                }
            );
        }
    }

    static final class PaymentService {
        private final Tracer tracer;

        PaymentService(Tracer tracer) {
            this.tracer = tracer;
        }

        void charge(String orderId) throws Exception {
            tracer.inSpan(
                "payment.charge",
                null,
                () -> {
                    Span span = tracer.currentSpan();

                    span.setAttribute("order.id", orderId);

                    TimeUnit.MILLISECONDS.sleep(15);

                    span.addEvent("payment.authorized");

                    return null;
                }
            );
        }
    }

    static final class OrderService {
        private final Tracer tracer;
        private final InventoryService inventory;
        private final PaymentService payment;

        OrderService(Tracer tracer) {
            this.tracer = tracer;
            this.inventory = new InventoryService(tracer);
            this.payment = new PaymentService(tracer);
        }

        void createOrder(String orderId) throws Exception {
            tracer.inSpan(
                "order.create",
                null,
                () -> {
                    Span root = tracer.currentSpan();

                    root.setAttribute("order.id", orderId);
                    root.setAttribute("http.method", "POST");

                    root.addEvent("order.accepted");

                    inventory.reserve(orderId);
                    payment.charge(orderId);

                    root.addEvent("order.completed");

                    return null;
                }
            );
        }
    }

    public static void main(String[] args) {
        TraceExporter exporter = new TraceExporter();

        Tracer tracer = new Tracer(
            "enterprise-order-service",
            new ProbabilitySampler(1.0),
            exporter
        );

        OrderService orderService = new OrderService(tracer);

        try {
            orderService.createOrder("ORD-2026-1001");

            System.out.println("Distributed tracing report");

            for (Span span : exporter.getSpans()) {
                System.out.printf(
                    "%-22s trace=%s span=%s parent=%s duration=%.3fms status=%s%n",
                    span.name(),
                    span.context().traceId(),
                    span.context().spanId(),
                    span.parentSpanId(),
                    span.durationMillis(),
                    span.status()
                );
            }

            Span root = exporter.getSpans().stream()
                .filter(s -> s.name().equals("order.create"))
                .findFirst()
                .orElseThrow();

            List<Span> trace = exporter.findTrace(
                root.context().traceId()
            );

            if (trace.size() != 3) {
                throw new IllegalStateException("Unexpected span count");
            }

            for (Span span : trace) {
                if (span != root &&
                    !root.context().spanId().equals(span.parentSpanId())) {
                    throw new IllegalStateException(
                        "Invalid span parent relationship"
                    );
                }
            }

            String header = tracer.inject(root);
            SpanContext extracted = tracer.extract(header);

            if (!extracted.traceId().equals(root.context().traceId())) {
                throw new IllegalStateException(
                    "Trace propagation failed"
                );
            }

            exporter.save(Path.of("java-traces.json"));

            System.out.println("W3C traceparent: " + header);
            System.out.println("Trace validation successful.");

        } catch (Exception exception) {
            System.err.println(
                "Tracing operation failed: " + exception.getMessage()
            );

            exception.printStackTrace();
            System.exit(1);
        }
    }
}
