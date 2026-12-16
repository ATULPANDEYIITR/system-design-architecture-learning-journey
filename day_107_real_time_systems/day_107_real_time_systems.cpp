/*
 * REAL-TIME EVENT STREAMING HUB
 *
 * C++17 implementation demonstrating:
 * - WebSocket-style JSON event messages
 * - Server-Sent Events formatting
 * - Event broadcasting
 * - Bounded subscriber queues
 * - Event replay
 * - Heartbeats
 * - Subscriber management
 *
 * Dependencies: C++17 standard library only.
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic main.cpp -o streaming_hub
 *
 * Execute:
 * ./streaming_hub
 */

#include <algorithm>
#include <cstdint>
#include <deque>
#include <iomanip>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

using namespace std;

constexpr size_t MAX_PAYLOAD_BYTES = 64 * 1024;
constexpr size_t MAX_HISTORY = 1000;
constexpr size_t MAX_QUEUE_SIZE = 100;

string jsonEscape(const string& input) {
    ostringstream output;

    for (unsigned char c : input) {
        switch (c) {
            case '"': output << "\\\""; break;
            case '\\': output << "\\\\"; break;
            case '\b': output << "\\b"; break;
            case '\f': output << "\\f"; break;
            case '\n': output << "\\n"; break;
            case '\r': output << "\\r"; break;
            case '\t': output << "\\t"; break;

            default:
                if (c < 0x20) {
                    output << "\\u"
                           << hex << setw(4) << setfill('0')
                           << static_cast<int>(c)
                           << dec;
                } else {
                    output << static_cast<char>(c);
                }
        }
    }

    return output.str();
}

struct Event {
    uint64_t id;
    string type;
    string data;
    int64_t timestamp;

    string toJson() const {
        ostringstream output;

        output << "{"
               << "\"id\":" << id << ","
               << "\"type\":\"" << jsonEscape(type) << "\","
               << "\"data\":" << data << ","
               << "\"timestamp\":" << timestamp
               << "}";

        return output.str();
    }

    string toSSE() const {
        return "id: " + to_string(id) +
               "\nevent: " + type +
               "\ndata: " + data + "\n\n";
    }
};

class Subscriber {
private:
    deque<Event> queue;

public:
    string id;
    string protocol;
    size_t droppedEvents = 0;
    bool connected = true;

    Subscriber(string subscriberId, string protocolName)
        : id(move(subscriberId)), protocol(move(protocolName)) {}

    void receive(const Event& event) {
        if (!connected) return;

        if (queue.size() >= MAX_QUEUE_SIZE) {
            queue.pop_front();
            ++droppedEvents;
        }

        queue.push_back(event);
    }

    bool consume(Event& event) {
        if (queue.empty()) return false;

        event = move(queue.front());
        queue.pop_front();

        return true;
    }

    void close() {
        connected = false;
        queue.clear();
    }
};

class EventStreamingHub {
private:
    uint64_t nextId = 1;
    uint64_t nextSubscriberId = 1;

    deque<Event> history;
    map<string, Subscriber> subscribers;

    static bool validEventType(const string& type) {
        return !type.empty() && type.size() <= 100 &&
               all_of(type.begin(), type.end(), [](unsigned char c) {
                   return c >= 0x20 && c <= 0x7E;
               });
    }

    static bool validJsonObject(const string& data) {
        if (data.size() > MAX_PAYLOAD_BYTES) return false;

        size_t start = data.find_first_not_of(" \t\r\n");
        size_t end = data.find_last_not_of(" \t\r\n");

        if (start == string::npos || end == string::npos) {
            return false;
        }

        if (data[start] != '{' || data[end] != '}') {
            return false;
        }

        int depth = 0;
        bool inString = false;
        bool escaped = false;

        for (size_t i = start; i <= end; ++i) {
            char c = data[i];

            if (inString) {
                if (escaped) {
                    escaped = false;
                } else if (c == '\\') {
                    escaped = true;
                } else if (c == '"') {
                    inString = false;
                }
                continue;
            }

            if (c == '"') {
                inString = true;
            } else if (c == '{' || c == '[') {
                ++depth;
            } else if (c == '}' || c == ']') {
                --depth;

                if (depth < 0) return false;
            }
        }

        return !inString && !escaped && depth == 0;
    }

public:
    string subscribe(const string& protocol = "websocket") {
        if (protocol != "websocket" && protocol != "sse") {
            throw invalid_argument("Unsupported streaming protocol.");
        }

        string id = "subscriber-" + to_string(nextSubscriberId++);

        subscribers.emplace(
            piecewise_construct,
            forward_as_tuple(id),
            forward_as_tuple(id, protocol)
        );

        cout << "Connected: " << id
             << " (" << protocol << ")\n";

        return id;
    }

    Event publish(const string& type, const string& data) {
        if (!validEventType(type)) {
            throw invalid_argument("Invalid event type.");
        }

        if (!validJsonObject(data)) {
            throw invalid_argument("Event data must be a valid JSON object.");
        }

        int64_t timestamp = static_cast<int64_t>(
            time(nullptr)
        );

        Event event{
            nextId++,
            type,
            data,
            timestamp
        };

        history.push_back(event);

        if (history.size() > MAX_HISTORY) {
            history.pop_front();
        }

        for (auto& [id, subscriber] : subscribers) {
            subscriber.receive(event);
        }

        cout << "Published event " << event.id << "\n";

        return event;
    }

    vector<Event> replay(uint64_t lastEventId) const {
        vector<Event> result;

        for (const Event& event : history) {
            if (event.id > lastEventId) {
                result.push_back(event);
            }
        }

        return result;
    }

    void drain(const string& subscriberId) {
        auto it = subscribers.find(subscriberId);

        if (it == subscribers.end()) {
            throw invalid_argument("Subscriber does not exist.");
        }

        Subscriber& subscriber = it->second;
        Event event;

        while (subscriber.consume(event)) {
            if (subscriber.protocol == "sse") {
                cout << event.toSSE();
            } else {
                cout << event.toJson() << "\n";
            }
        }
    }

    bool unsubscribe(const string& subscriberId) {
        auto it = subscribers.find(subscriberId);

        if (it == subscribers.end()) return false;

        it->second.close();
        subscribers.erase(it);

        cout << "Disconnected: " << subscriberId << "\n";

        return true;
    }

    string heartbeat() const {
        return ": heartbeat\n\n";
    }

    void statistics() const {
        size_t dropped = 0;

        for (const auto& [id, subscriber] : subscribers) {
            dropped += subscriber.droppedEvents;
        }

        cout << "{\n"
             << "  \"total_events\": " << nextId - 1 << ",\n"
             << "  \"history_size\": " << history.size() << ",\n"
             << "  \"active_subscribers\": " << subscribers.size() << ",\n"
             << "  \"dropped_events\": " << dropped << "\n"
             << "}\n";
    }
};

int main() {
    try {
        EventStreamingHub hub;

        cout << "\nREAL-TIME EVENT STREAMING DEMONSTRATION\n";
        cout << string(48, '=') << "\n";

        string websocket = hub.subscribe("websocket");
        string sse = hub.subscribe("sse");

        hub.publish("system.status", R"({"status":"online"})");

        hub.publish(
            "sensor.temperature",
            R"({"value":26.5,"unit":"C"})"
        );

        hub.publish(
            "sensor.humidity",
            R"({"value":62,"unit":"%"})"
        );

        hub.publish(
            "system.alert",
            R"({"level":"info","message":"All systems operational"})"
        );

        cout << "\nWEBSOCKET-STYLE JSON MESSAGES\n";
        cout << string(48, '-') << "\n";

        hub.drain(websocket);

        cout << "\nSERVER-SENT EVENTS\n";
        cout << string(48, '-') << "\n";

        hub.drain(sse);

        cout << "\nHEARTBEAT\n";
        cout << hub.heartbeat() << "\n";

        cout << "EVENT REPLAY AFTER ID 2\n";

        for (const Event& event : hub.replay(2)) {
            cout << event.toJson() << "\n";
        }

        cout << "\nSTATISTICS\n";
        hub.statistics();

        hub.unsubscribe(websocket);
        hub.unsubscribe(sse);

    } catch (const exception& error) {
        cerr << "Application error: "
             << error.what() << "\n";

        return 1;
    }

    return 0;
}
