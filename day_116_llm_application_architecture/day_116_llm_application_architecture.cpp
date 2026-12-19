// Day 116 - LLM Application Architecture: token budget, tenant cache and model fallback.
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>
struct Request{std::string tenant,prompt;int estimatedTokens;};
using Cache=std::map<std::string,std::string>;
std::string keyFor(const Request&r){return r.tenant+"|"+r.prompt;}
std::string callModel(const std::string&model,const std::string&prompt){
 if(model=="primary")throw std::runtime_error("primary provider timeout");
 return model+" response to: "+prompt.substr(0,40);
}
std::string handle(const Request&r,Cache&cache){
 if(r.prompt.empty())return "REJECTED: empty prompt";
 if(r.estimatedTokens>4000)return "REJECTED: token budget exceeded";
 const auto key=keyFor(r);if(cache.count(key))return "CACHE_HIT: "+cache.at(key);
 for(const auto&model:std::vector<std::string>{"primary","fallback"}){
  try{auto answer=callModel(model,r.prompt);cache[key]=answer;return "OK "+model+": "+answer;}
  catch(const std::exception&e){std::cout<<"attempt failed: "<<e.what()<<"\n";}
 }
 return "UNAVAILABLE";
}
int main(){
 Cache cache;
 for(const auto&r:std::vector<Request>{{"tenant-A","Explain idempotency",900},{"tenant-A","Explain idempotency",900},
  {"tenant-B","Explain idempotency",900},{"tenant-A","long prompt",9000}})
  std::cout<<handle(r,cache)<<"\n";
 std::cout<<"Production needs output validation, quotas, prompt versioning and privacy controls.\n";
}