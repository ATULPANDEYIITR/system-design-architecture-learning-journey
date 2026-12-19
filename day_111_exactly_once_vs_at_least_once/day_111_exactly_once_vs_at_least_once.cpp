// Day 111 - delivery semantics and idempotent event consumer. C++17.
#include <iostream>
#include <set>
#include <string>
#include <vector>
struct Event { std::string id,type; int amount; };
int main() {
    const std::vector<Event> events = {
        {"evt-1001","order-paid",500},{"evt-1002","order-paid",750},
        {"evt-1001","order-paid",500},{"evt-1003","refund-issued",250},
        {"evt-1002","order-paid",750}
    };
    int atLeastOnceTotal=0;
    for(const auto& e:events) atLeastOnceTotal+=e.amount;
    std::set<std::string> processed;
    int idempotentTotal=0, applied=0;
    for(const auto& e:events) {
        if(!processed.insert(e.id).second) { std::cout<<"duplicate ignored: "<<e.id<<"\n"; continue; }
        idempotentTotal+=e.amount; ++applied;
    }
    std::cout<<"At-least-once deliveries="<<events.size()<<", total effects="<<atLeastOnceTotal<<"\n";
    std::cout<<"Idempotent effects="<<applied<<", total="<<idempotentTotal<<"\n";
    std::cout<<"Use a durable unique key and an atomic business transaction in production.\n";
}
