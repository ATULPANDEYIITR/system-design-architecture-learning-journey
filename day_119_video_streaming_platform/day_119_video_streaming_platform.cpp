// Day 119 - Video Streaming: state machine and adaptive bitrate selection. C++17.
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
struct Rendition{std::string name;int bitrate;};
std::map<std::string,std::set<std::string>> allowed={
 {"UPLOADED",{"VALIDATED","FAILED"}},{"VALIDATED",{"QUEUED","FAILED"}},
 {"QUEUED",{"TRANSCODING","FAILED"}},{"TRANSCODING",{"PACKAGED","FAILED"}},
 {"PACKAGED",{"PUBLISHED","FAILED"}},{"PUBLISHED",{}},{"FAILED",{"QUEUED"}}};
std::string transition(const std::string&current,const std::string&next){
 if(!allowed.count(current)||!allowed[current].count(next))throw std::runtime_error("illegal state transition");
 return next;
}
int main(){
 std::string state="UPLOADED";
 for(const auto&next:std::vector<std::string>{"VALIDATED","QUEUED","TRANSCODING","PACKAGED","PUBLISHED"}){
  state=transition(state,next);std::cout<<"asset-44: "<<state<<"\n";}
 std::vector<Rendition> rs={{"360p",800},{"720p",2500},{"1080p",5000}};
 for(int bw:{1200,4000,8000}){
  const Rendition*best=nullptr;for(const auto&r:rs)if(r.bitrate<=bw*.75&&(!best||r.bitrate>best->bitrate))best=&r;
  std::cout<<bw<<" kbps -> "<<(best?best->name:"no safe rendition")<<"\n";
 }
 std::cout<<"Playback should adapt using throughput, buffer and device constraints.\n";
}