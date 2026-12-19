// C++17 DAG scheduling with cycle detection (Kahn's algorithm).
#include <iostream>
#include <map>
#include <queue>
#include <stdexcept>
#include <string>
#include <vector>
std::vector<std::string> orderOf(const std::map<std::string,std::vector<std::string>>& graph){
 std::map<std::string,int> indegree;std::map<std::string,std::vector<std::string>> children;
 for(const auto&[task,deps]:graph){indegree[task]=static_cast<int>(deps.size());children[task]={};}
 for(const auto&[task,deps]:graph)for(const auto&dep:deps){
  if(!graph.count(dep))throw std::runtime_error("unknown dependency "+dep);children[dep].push_back(task);}
 std::queue<std::string> ready;for(const auto&[task,n]:indegree)if(n==0)ready.push(task);
 std::vector<std::string> order;
 while(!ready.empty()){auto current=ready.front();ready.pop();order.push_back(current);
  for(const auto&child:children[current])if(--indegree[child]==0)ready.push(child);}
 if(order.size()!=graph.size())throw std::runtime_error("dependency cycle detected");return order;
}
int main(){
 std::map<std::string,std::vector<std::string>> tasks={
 {"extract_orders",{}},{"validate_orders",{"extract_orders"}},{"deduplicate_orders",{"validate_orders"}},
 {"build_daily_sales",{"deduplicate_orders"}},{"publish_metrics",{"build_daily_sales"}},
 {"extract_customers",{}},{"join_customers",{"deduplicate_orders","extract_customers"}}};
 auto result=orderOf(tasks);for(std::size_t i=0;i<result.size();++i)std::cout<<i+1<<" "<<result[i]<<"\n";
 std::cout<<"Independent tasks can run in parallel.\n";
}