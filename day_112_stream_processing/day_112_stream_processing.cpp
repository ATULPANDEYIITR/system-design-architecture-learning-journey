// C++17 event-time tumbling windows; timestamps are epoch seconds.
#include <iostream>
#include <map>
#include <string>
#include <tuple>
#include <vector>
struct Event{std::string id,key;int value;long long time;};
int main(){
 const std::vector<Event> events={{"evt-1","payments",120,1797674405},{"evt-2","payments",80,1797674420},
 {"evt-3","payments",60,1797674470},{"evt-4","orders",200,1797674440},{"evt-5","payments",30,1797674380}};
 long long maxTime=0;for(const auto&e:events)if(e.time>maxTime)maxTime=e.time;
 const long long watermark=maxTime-30;
 std::map<std::pair<std::string,long long>,int> totals;std::vector<std::string> late;
 for(const auto&e:events){if(e.time<watermark-60){late.push_back(e.id);continue;}
  totals[{e.key,e.time-e.time%60}]+=e.value;}
 std::cout<<"watermark_epoch="<<watermark<<"\n";
 for(const auto&[key,value]:totals)std::cout<<key.first<<" window="<<key.second<<" sum="<<value<<"\n";
 std::cout<<"late:";for(const auto&id:late)std::cout<<" "<<id;std::cout<<"\n";
 std::cout<<"A watermark estimates event-time completeness.\n";
}