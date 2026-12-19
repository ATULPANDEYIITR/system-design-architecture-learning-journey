// Day 109 - Consensus: majority quorum simulation. C++17.
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
struct Node { std::string id; bool available; bool acknowledged; };
int quorumSize(int n) {
    if (n <= 0) throw std::invalid_argument("cluster size must be positive");
    return n / 2 + 1;
}
void decide(const std::vector<Node>& nodes, const std::string& proposal) {
    if (proposal.empty()) throw std::invalid_argument("empty proposal");
    int votes = 0;
    for (const auto& n : nodes) if (n.available && n.acknowledged) ++votes;
    int required = quorumSize(static_cast<int>(nodes.size()));
    std::cout << proposal << ": votes=" << votes << ", quorum=" << required
              << ", decision=" << (votes >= required ? "COMMIT" : "NO_QUORUM") << "\n";
}
int main() {
    std::vector<Node> nodes = {
        {"n1",true,true},{"n2",true,true},{"n3",true,true},
        {"n4",false,false},{"n5",false,false}
    };
    std::cout << "Five-node cluster quorum: " << quorumSize(5) << "\n";
    decide(nodes, "order-42");
    nodes[2].acknowledged = false;
    decide(nodes, "order-43");
    std::cout << "A quorum simulation is not a full consensus implementation.\n";
}
