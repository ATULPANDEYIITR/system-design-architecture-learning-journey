// Day 114 - capability, context, latency and cost-aware model selection.
#include <iostream>
#include <optional>
#include <string>
#include <vector>
struct Model{std::string name,capability;int context,p95;double cost;bool healthy;};
std::optional<Model> route(const std::vector<Model>&models,const std::string&cap,int tokens,int budget){
 std::optional<Model> best;
 for(const auto&m:models){if(!m.healthy||m.capability!=cap||tokens>m.context||m.p95>budget)continue;
  if(!best||m.cost<best->cost)best=m;}return best;
}
int main(){
 std::vector<Model> models={{"small-fast","classification",4096,180,.2,true},{"balanced","general",16000,450,.8,true},
 {"large-reasoning","reasoning",64000,1100,3.5,true},{"offline-model","general",32000,300,.5,false}};
 struct Request{std::string cap;int tokens,budget;};
 for(const auto&r:std::vector<Request>{{"classification",1200,250},{"general",8000,600},{"reasoning",20000,900},{"general",20000,500}}){
  auto m=route(models,r.cap,r.tokens,r.budget);std::cout<<(m?m->name:"NO_CAPACITY")<<" "<<r.cap<<" tokens="<<r.tokens<<"\n";}
 std::cout<<"Production routing also enforces safety and tenant policies.\n";
}