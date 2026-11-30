#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <memory>
#include <random>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * Distributed Tracing Engine
 *
 * C++17 implementation of:
 * - Trace and span identifiers
 * - Span hierarchy
 * - Parent-child context
 * - Request lifecycle tracking
 * - W3C traceparent serialization
 * - Span attributes and events
 * - Error recording
 * - Sampling
 * - Trace reporting
 */

using Clock = std::chrono::steady_clock;

enum class SpanStatus {
    UNSET,
    OK,
    ERROR
};

std::string statusName(SpanStatus status) {
    switch (status) {
        case SpanStatus::UNSET: return "UNSET";
        case SpanStatus::OK: return "OK";
        case SpanStatus::ERROR: return "ERROR";
    }
    return "UNKNOWN";
}

class IdGenerator {
private:
    std::mt19937_64 engine;

public:
    IdGenerator()
        : engine(std::random_device{}()) {}

    std::string generate(std::size_t length) {
        static const char* digits = "0123456789abcdef";

        std::string result;
        result.reserve(length);

        for (std::size_t i = 0; i < length; ++i) {
            result.push_back(digits[engine() % 16]);
        }

        if (result.find_first_not_of('0') == std::string::npos) {
            result.back() = '1';
        }

        return result;
    }

    std::string traceId() {
        return generate(32);
    }

    std::string spanId() {
        return generate(16);
    }
};

struct SpanContext {
    std::string traceId;
    std::string spanId;
    std::uint8_t flags = 1;

    std::string serialize() const {
        return "00-" + traceId + "-" + spanId + "-" +
            [&]() {
                std::ostringstream out;
                out << std::hex << std::setw(2)
                    << std::setfill('0')
                    << static_cast<int>(flags);
                return out.str();
            }();
    }

    static bool validHex(const std::string& value) {
        return std::all_of(
            value.begin(),
            value.end(),
            [](unsigned char c) {
                return (c >= '0' && c <= '9') ||
                       (c >= 'a' && c <= 'f');
            }
        );
    }

    static SpanContext parse(const std::string& header) {
        if (header.size() != 55 ||
            header.substr(0, 3) != "00-") {
            throw std::invalid_argument("Invalid traceparent");
        }

        std::string traceId = header.substr(3, 32);
        std::string spanId = header.substr(36, 16);
        std::string flags = header.substr(53, 2);

        if (!validHex(traceId) ||
            !validHex(spanId) ||
            !validHex(flags) ||
            traceId == std::string(32, '0') ||
            spanId == std::string(16, '0')) {
            throw std::invalid_argument("Invalid trace identifiers");
        }

        unsigned int parsedFlags = 0;
        std::stringstream stream;
        stream << std::hex << flags;
        stream >> parsedFlags;

        return {traceId, spanId,
                static_cast<std::uint8_t>(parsedFlags)};
    }
};

struct SpanEvent {
    std::string name;
    std::string timestamp;
};

class Span {
private:
    Clock::time_point start;
    Clock::time_point finish;

public:
    std::string name;
    SpanContext context;
    std::string parentSpanId;
    bool ended = false;
    SpanStatus status = SpanStatus::UNSET;

    std::map<std::string, std::string> attributes;
    std::vector<SpanEvent> events;
    std::string errorMessage;

    Span(
        std::string spanName,
        SpanContext spanContext,
        std::string parent
    )
        : start(Clock::now()),
          name(std::move(spanName)),
          context(std::move(spanContext)),
          parentSpanId(std::move(parent)) {

        if (name.empty() || name.size() > 128) {
            throw std::invalid_argument("Invalid span name");
        }
    }

    void setAttribute(
        const std::string& key,
        const std::string& value
    ) {
        if (key.empty() || key.size() > 128) {
            throw std::invalid_argument("Invalid attribute key");
        }

        if (value.size() > 1024) {
            throw std::invalid_argument("Attribute value too long");
        }

        attributes[key] = value;
    }

    void addEvent(const std::string& eventName) {
        events.push_back({
            eventName,
            std::to_string(
                std::chrono::duration_cast<
                    std::chrono::microseconds
                >(Clock::now().time_since_epoch()).count()
            )
        });
    }

    void recordError(const std::string& message) {
        status = SpanStatus::ERROR;
        errorMessage = message.substr(0, 512);
        addEvent("exception");
    }

    void end() {
        if (ended) {
            throw std::logic_error("Span already ended");
        }

        finish = Clock::now();
        ended = true;

        if (status == SpanStatus::UNSET) {
            status = SpanStatus::OK;
        }
    }

    double durationMilliseconds() const {
        if (!ended) {
            throw std::logic_error("Span has not ended");
        }

        return std::chrono::duration<double, std::milli>(
            finish - start
        ).count();
    }
};

class TraceExporter {
private:
    std::vector<std::shared_ptr<Span>> spans;

public:
    void exportSpan(const std::shared_ptr<Span>& span) {
        if (!span || !span->ended) {
            throw std::invalid_argument(
                "Only completed spans can be exported"
            );
        }

        spans.push_back(span);
    }

    const std::vector<std::shared_ptr<Span>>& getSpans() const {
        return spans;
    }

    void printReport() const {
        std::cout << "\nDistributed Trace Report\n";

        for (const auto& span : spans) {
            std::cout
                << "Service operation: " << span->name
                << "\nTrace ID: " << span->context.traceId
                << "\nSpan ID: " << span->context.spanId
                << "\nParent: "
                << (span->parentSpanId.empty()
                    ? "ROOT"
                    : span->parentSpanId)
                << "\nDuration: "
                << std::fixed << std::setprecision(3)
                << span->durationMilliseconds()
                << " ms"
                << "\nStatus: " << statusName(span->status)
                << "\n\n";
        }
    }
};

class Tracer {
private:
    IdGenerator generator;
    TraceExporter exporter;
    double samplingRate;

public:
    explicit Tracer(double rate = 1.0)
        : samplingRate(rate) {
        if (rate < 0.0 || rate > 1.0) {
            throw std::invalid_argument("Invalid sampling rate");
        }
    }

    std::shared_ptr<Span> startRootSpan(
        const std::string& name
    ) {
        std::random_device random;
        std::mt19937 engine(random());
        std::uniform_real_distribution<double> distribution(0, 1);

        if (distribution(engine) >= samplingRate) {
            return nullptr;
        }

        SpanContext context{
            generator.traceId(),
            generator.spanId(),
            1
        };

        return std::make_shared<Span>(name, context, "");
    }

    std::shared_ptr<Span> startChildSpan(
        const std::string& name,
        const SpanContext& parent
    ) {
        if ((parent.flags & 1) == 0) {
            return nullptr;
        }

        SpanContext context{
            parent.traceId,
            generator.spanId(),
            parent.flags
        };

        return std::make_shared<Span>(
            name,
            context,
            parent.spanId
        );
    }

    void finish(const std::shared_ptr<Span>& span) {
        if (!span) return;

        span->end();
        exporter.exportSpan(span);
    }

    TraceExporter& getExporter() {
        return exporter;
    }

    IdGenerator& getGenerator() {
        return generator;
    }
};

class InventoryService {
private:
    Tracer& tracer;

public:
    explicit InventoryService(Tracer& t) : tracer(t) {}

    void reserve(const SpanContext& parent) {
        auto span = tracer.startChildSpan(
            "inventory.reserve",
            parent
        );

        if (!span) return;

        try {
            span->setAttribute("inventory.action", "reserve");
            span->addEvent("inventory.validation.started");

            std::chrono::milliseconds delay(12);
            std::this_thread::sleep_for(delay);

            span->addEvent("inventory.reservation.completed");
            tracer.finish(span);

        } catch (const std::exception& e) {
            span->recordError(e.what());
            tracer.finish(span);
            throw;
        }
    }
};

class PaymentService {
private:
    Tracer& tracer;

public:
    explicit PaymentService(Tracer& t) : tracer(t) {}

    void charge(const SpanContext& parent) {
        auto span = tracer.startChildSpan(
            "payment.charge",
            parent
        );

        if (!span) return;

        try {
            span->setAttribute("payment.provider", "internal");
            span->addEvent("payment.authorization.started");

            std::this_thread::sleep_for(
                std::chrono::milliseconds(15)
            );

            span->addEvent("payment.authorized");
            tracer.finish(span);

        } catch (const std::exception& e) {
            span->recordError(e.what());
            tracer.finish(span);
            throw;
        }
    }
};

class OrderService {
private:
    Tracer& tracer;
    InventoryService inventory;
    PaymentService payment;

public:
    explicit OrderService(Tracer& t)
        : tracer(t), inventory(t), payment(t) {}

    void createOrder(const std::string& orderId) {
        auto root = tracer.startRootSpan("order.create");

        if (!root) {
            std::cout << "Request not sampled\n";
            return;
        }

        try {
            root->setAttribute("order.id", orderId);
            root->setAttribute("http.method", "POST");
            root->addEvent("order.accepted");

            inventory.reserve(root->context);
            payment.charge(root->context);

            root->addEvent("order.completed");
            tracer.finish(root);

        } catch (const std::exception& e) {
            root->recordError(e.what());
            tracer.finish(root);
            throw;
        }
    }
};

int main() {
    try {
        Tracer tracer(1.0);

        OrderService service(tracer);

        service.createOrder("ORD-1001");

        tracer.getExporter().printReport();

        const auto& spans = tracer.getExporter().getSpans();

        if (spans.size() != 3) {
            throw std::runtime_error("Unexpected span count");
        }

        const auto root = spans.front();

        for (const auto& span : spans) {
            if (span->context.traceId != root->context.traceId) {
                throw std::runtime_error("Trace ID mismatch");
            }

            if (span != root &&
                span->parentSpanId != root->context.spanId) {
                throw std::runtime_error("Invalid span hierarchy");
            }
        }

        const std::string header =
            root->context.serialize();

        const SpanContext extracted =
            SpanContext::parse(header);

        if (extracted.traceId != root->context.traceId) {
            throw std::runtime_error("Propagation failure");
        }

        std::cout << "All tracing validations passed.\n";
        std::cout << "W3C traceparent: " << header << "\n";

    } catch (const std::exception& error) {
        std::cerr << "Tracing failure: "
                  << error.what() << "\n";
        return 1;
    }

    return 0;
}
