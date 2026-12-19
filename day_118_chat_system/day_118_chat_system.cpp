// Day 118 - Chat System: idempotent send and per-room sequence. C++17.
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>
struct Message{std::string room,sender,clientId,body;int sequence;};
class ChatStore{
 std::map<std::string,int> next;
 std::map<std::tuple<std::string,std::string,std::string>,Message> dedupe;
 std::map<std::string,std::vector<Message>> history;
public:
 Message send(const std::string&room,const std::string&sender,const std::string&client,const std::string&body){
  if(room.empty()||sender.empty()||client.empty()||body.empty())throw std::invalid_argument("missing message field");
  auto key=std::make_tuple(room,sender,client);auto found=dedupe.find(key);if(found!=dedupe.end())return found->second;
  int seq=++next[room];Message message{room,sender,client,body,seq};dedupe[key]=message;history[room].push_back(message);return message;
 }
};
int main(){ChatStore store;auto a=store.send("room-7","user-A","client-msg-A","Hello");
 auto retry=store.send("room-7","user-A","client-msg-A","Hello");auto b=store.send("room-7","user-B","client-msg-B","Hi");
 std::cout<<"first sequence="<<a.sequence<<" retry sequence="<<retry.sequence<<" next sequence="<<b.sequence<<"\n";
 std::cout<<"Message order is scoped to the room, not a global clock.\n";
}