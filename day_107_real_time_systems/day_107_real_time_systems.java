/*
 * REAL-TIME EVENT STREAMING HUB
 *
 * Java 17 implementation demonstrating:
 * - WebSocket-style JSON messages
 * - Server-Sent Events formatting
 * - Event broadcasting
 * - Bounded subscriber queues
 * - Event replay
 * - Heartbeats
 * - Subscriber lifecycle management
 *
 * Dependencies: Java 17 standard library only.
 *
 * Compile:
 * javac RealTimeStreamingHub.java
 *
 * Execute:
 * java RealTimeStreamingHub
 */

import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

public class RealTimeStreamingHub {

    private static final int MAX_PAYLOAD_BYTES = 64 * 1024;
    private static final int MAX_HISTORY = 1000;
    private static final int MAX_QUEUE_SIZE = 100;

    static final class Event {
        final long id;
        final String type;
        final Map<String, Object> data;
        final Instant timestamp;

        Event(
            long id,
            String type,
            Map<String, Object> data,
            Instant timestamp
        ) {
            this.id = id;
            this.type = type;
            this.data = Map.copyOf(data);
            this.timestamp = timestamp;
        }

        String toJson() {
            return "{"
                + "\"id\":" + id + ","
                + "\"type\":\"" + escape(type) + "\","
                + "\"data\":" + serialize(data) + ","
                + "\"timestamp\":\"" + timestamp + "\""
                + "}";
        }

        String toSSE() {
            return "id: " + id + "\n"
                + "event: " + type + "\n"
                + "data: " + serialize(data) + "\n\n";
        }
    }

    static final class Subscriber {
        final String id;
        final String protocol;

        final ArrayDeque<Event> queue = new ArrayDeque<>();

        long droppedEvents = 0;
        boolean connected = true;

        Subscriber(String protocol) {
            this.id = UUID.randomUUID().toString();
            this.protocol = protocol;
        }

        void receive(Event event) {
            if (!connected) return;

            if (queue.size() >= MAX_QUEUE_SIZE) {
                queue.removeFirst();
                droppedEvents++;
            }

            queue.addLast(event);
        }

        Event consume() {
            return queue.pollFirst();
        }

        void close() {
            connected = false;
            queue.clear();
        }
    }

    static final class EventStreamingHub {

        private long nextId = 1;

        private final ArrayDeque<Event> history =
            new ArrayDeque<>();

        private final Map<String, Subscriber> subscribers =
            new LinkedHashMap<>();

        synchronized Subscriber subscribe(String protocol) {
            if (!protocol.equals("websocket")
                    && !protocol.equals("sse")) {
                throw new IllegalArgumentException(
                    "Unsupported streaming protocol."
                );
            }

            Subscriber subscriber = new Subscriber(protocol);

            subscribers.put(subscriber.id, subscriber);

            System.out.println(
                "Connected: " + subscriber.id
                + " (" + protocol + ")"
            );

            return subscriber;
        }

        synchronized Event publish(
            String type,
            Map<String, Object> data
        ) {
            validateEvent(type, data);

            Event event = new Event(
                nextId++,
                type,
                data,
                Instant.now()
            );

            history.addLast(event);

            if (history.size() > MAX_HISTORY) {
                history.removeFirst();
            }

            for (Subscriber subscriber : subscribers.values()) {
                subscriber.receive(event);
            }

            System.out.println(
                "Published event " + event.id
            );

            return event;
        }

        private void validateEvent(
            String type,
            Map<String, Object> data
        ) {
            if (type == null || type.isBlank() || type.length() > 100) {
                throw new IllegalArgumentException(
                    "Event type must contain 1-100 characters."
                );
            }

            if (type.contains("\n") || type.contains("\r")) {
                throw new IllegalArgumentException(
                    "Event type cannot contain line breaks."
                );
            }

            if (data == null) {
                throw new IllegalArgumentException(
                    "Event data cannot be null."
                );
            }

            String serialized = serialize(data);

            int payloadSize = serialized.getBytes(
                StandardCharsets.UTF_8
            ).length;

            if (payloadSize > MAX_PAYLOAD_BYTES) {
                throw new IllegalArgumentException(
                    "Event payload exceeds 64 KB."
                );
            }
        }

        synchronized List<Event> replay(long lastEventId) {
            if (lastEventId < 0) {
                throw new IllegalArgumentException(
                    "Event cursor must be non-negative."
                );
            }

            List<Event> result = new ArrayList<>();

            for (Event event : history) {
                if (event.id > lastEventId) {
                    result.add(event);
                }
            }

            return result;
        }

        synchronized void drain(Subscriber subscriber) {
            if (!subscribers.containsKey(subscriber.id)) {
                throw new IllegalArgumentException(
                    "Subscriber is not connected."
                );
            }

            Event event;

            while ((event = subscriber.consume()) != null) {
                if (subscriber.protocol.equals("sse")) {
                    System.out.print(event.toSSE());
                } else {
                    System.out.println(event.toJson());
                }
            }
        }

        synchronized boolean unsubscribe(String subscriberId) {
            Subscriber subscriber = subscribers.remove(subscriberId);

            if (subscriber == null) {
                return false;
            }

            subscriber.close();

            System.out.println(
                "Disconnected: " + subscriberId
            );

            return true;
        }

        synchronized String heartbeat() {
            return ": heartbeat\n\n";
        }

        synchronized void statistics() {
            long dropped = 0;

            for (Subscriber subscriber : subscribers.values()) {
                dropped += subscriber.droppedEvents;
            }

            System.out.println(
                "{\n"
                + "  \"total_events\": " + (nextId - 1) + ",\n"
                + "  \"history_size\": " + history.size() + ",\n"
                + "  \"active_subscribers\": " + subscribers.size() + ",\n"
                + "  \"dropped_events\": " + dropped + "\n"
                + "}"
            );
        }
    }

    private static String escape(String value) {
        return value
            .replace("\\", "\\\\")
            .replace("\"", "\\\"")
            .replace("\n", "\\n")
            .replace("\r", "\\r")
            .replace("\t", "\\t");
    }

    private static String serialize(Object value) {
        if (value == null) return "null";

        if (value instanceof String) {
            return "\"" + escape((String) value) + "\"";
        }

        if (value instanceof Boolean) {
            return value.toString();
        }

        if (value instanceof Number) {
            double number = ((Number) value).doubleValue();

            if (!Double.isFinite(number)) {
                throw new IllegalArgumentException(
                    "Non-finite numbers are not valid JSON."
                );
            }

            return value.toString();
        }

        if (value instanceof Map<?, ?> map) {
            List<String> entries = new ArrayList<>();

            for (Map.Entry<?, ?> entry : map.entrySet()) {
                if (!(entry.getKey() instanceof String)) {
                    throw new IllegalArgumentException(
                        "JSON object keys must be strings."
                    );
                }

                entries.add(
                    "\"" + escape((String) entry.getKey()) + "\":"
                    + serialize(entry.getValue())
                );
            }

            return "{" + String.join(",", entries) + "}";
        }

        if (value instanceof Iterable<?> iterable) {
            List<String> elements = new ArrayList<>();

            for (Object element : iterable) {
                elements.add(serialize(element));
            }

            return "[" + String.join(",", elements) + "]";
        }

        throw new IllegalArgumentException(
            "Unsupported JSON value: " + value.getClass().getName()
        );
    }

    private static Map<String, Object> object(
        Object... keyValues
    ) {
        if (keyValues.length % 2 != 0) {
            throw new IllegalArgumentException(
                "Invalid object arguments."
            );
        }

        Map<String, Object> result = new LinkedHashMap<>();

        for (int i = 0; i < keyValues.length; i += 2) {
            result.put(
                (String) keyValues[i],
                keyValues[i + 1]
            );
        }

        return result;
    }

    public static void main(String[] args) {
        try {
            EventStreamingHub hub = new EventStreamingHub();

            System.out.println(
                "\nREAL-TIME EVENT STREAMING DEMONSTRATION"
            );

            System.out.println("=".repeat(48));

            Subscriber websocket = hub.subscribe("websocket");
            Subscriber sse = hub.subscribe("sse");

            hub.publish(
                "system.status",
                object("status", "online")
            );

            hub.publish(
                "sensor.temperature",
                object("value", 26.5, "unit", "C")
            );

            hub.publish(
                "sensor.humidity",
                object("value", 62, "unit", "%")
            );

            hub.publish(
                "system.alert",
                object(
                    "level", "info",
                    "message", "All systems operational"
                )
            );

            System.out.println("\nWEBSOCKET-STYLE JSON MESSAGES");
            System.out.println("-".repeat(48));

            hub.drain(websocket);

            System.out.println("\nSERVER-SENT EVENTS");
            System.out.println("-".repeat(48));

            hub.drain(sse);

            System.out.println("\nHEARTBEAT");
            System.out.println(hub.heartbeat());

            System.out.println("EVENT REPLAY AFTER ID 2");

            for (Event event : hub.replay(2)) {
                System.out.println(event.toJson());
            }

            System.out.println("\nSTATISTICS");
            hub.statistics();

            hub.unsubscribe(websocket.id);
            hub.unsubscribe(sse.id);

        } catch (Exception exception) {
            System.err.println(
                "Streaming application failed: "
                + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
