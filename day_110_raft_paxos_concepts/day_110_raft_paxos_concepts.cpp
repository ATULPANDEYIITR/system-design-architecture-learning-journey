// Day 110 - Raft & Paxos concepts. Simplified single-decree Paxos acceptor.
#include <algorithm>
#include <iostream>
#include <optional>
#include <string>
#include <vector>
struct Promise { int acceptedBallot; std::optional<std::string> value; };
struct Acceptor {
    int promised=-1, acceptedBallot=-1;
    std::optional<std::string> acceptedValue;
    std::optional<Promise> prepare(int ballot) {
        if (ballot <= promised) return std::nullopt;
        promised=ballot; return Promise{acceptedBallot,acceptedValue};
    }
    bool accept(int ballot,const std::string& value) {
        if (ballot < promised) return false;
        promised=ballot; acceptedBallot=ballot; acceptedValue=value; return true;
    }
};
std::string paxosRound(std::vector<Acceptor>& nodes,int ballot,const std::string& proposed) {
    std::vector<Promise> promises;
    for(auto& node:nodes) { auto p=node.prepare(ballot); if(p) promises.push_back(*p); }
    const int quorum=static_cast<int>(nodes.size())/2+1;
    if(static_cast<int>(promises.size())<quorum) return "NO_PREPARE_QUORUM";
    std::optional<Promise> highest;
    for(const auto& p:promises) if(p.value && (!highest || p.acceptedBallot>highest->acceptedBallot)) highest=p;
    const std::string value=highest ? *highest->value : proposed;
    int accepted=0; for(auto& node:nodes) if(node.accept(ballot,value)) ++accepted;
    return accepted>=quorum ? "DECIDED "+value : "NO_ACCEPT_QUORUM";
}
int main(){
    std::vector<Acceptor> nodes(5);
    std::cout<<"Raft reminder: a candidate requires a majority of votes in its term.\n";
    std::cout<<"Paxos round: "<<paxosRound(nodes,7,"config-v1")<<"\n";
    std::cout<<"Next ballot: "<<paxosRound(nodes,8,"config-v2")<<"\n";
    std::cout<<"Simplified single-decree teaching model only.\n";
}
