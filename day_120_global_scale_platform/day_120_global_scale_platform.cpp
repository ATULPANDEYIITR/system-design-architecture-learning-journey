// Day 120 - Global-Scale Platform: capacity estimates and deterministic shard assignment.
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <string>
double averageQps(double dau,double requestsPerDay){return dau*requestsPerDay/86400.0;}
double peakQps(double dau,double requestsPerDay,double peakFactor){return averageQps(dau,requestsPerDay)*peakFactor;}
double storageGb(double dau,double requestsPerDay,double eventKb,double retentionDays,double replicas){
 return dau*requestsPerDay*eventKb*1024.0*retentionDays*replicas/(1024.0*1024*1024);
}
std::size_t shardForTenant(const std::string&tenant,std::size_t shards){
 if(shards==0)throw std::invalid_argument("shard count must be positive");
 return std::hash<std::string>{}(tenant)%shards; // stable only within the chosen C++ implementation/runtime
}
int main(){
 std::cout<<std::fixed<<std::setprecision(2);
 std::cout<<"Average QPS: "<<averageQps(10000000,30)<<"\n";
 std::cout<<"Peak QPS: "<<peakQps(10000000,30,4)<<"\n";
 std::cout<<"Retained replicated storage GB: "<<storageGb(10000000,30,1.5,30,3)<<"\n";
 for(const auto&t:{"tenant-A","tenant-B","tenant-C"})std::cout<<t<<" shard="<<shardForTenant(t,64)<<"\n";
 std::cout<<"Use a versioned stable hash in production; std::hash is implementation-dependent.\n";
}