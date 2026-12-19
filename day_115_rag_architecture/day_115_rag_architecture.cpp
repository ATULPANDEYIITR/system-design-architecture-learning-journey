// Day 115 - lexical retrieval baseline for RAG. C++17.
#include <algorithm>
#include <cctype>
#include <iostream>
#include <set>
#include <sstream>
#include <string>
#include <vector>
struct Chunk{std::string id,title,text;};
std::set<std::string> terms(std::string s){
 for(char&c:s)c=static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
 std::istringstream in(s);std::set<std::string> out;std::string token;
 while(in>>token){std::string clean;for(char c:token)if(std::isalnum(static_cast<unsigned char>(c)))clean+=c;if(!clean.empty())out.insert(clean);}
 return out;
}
int main(){
 std::vector<Chunk> docs={{"doc-hr-01","leave-policy","Employees receive 20 days annual leave."},
 {"doc-it-02","vpn-guide","Use company VPN for internal systems."},
 {"doc-sec-03","incident-response","Report suspected credential exposure immediately."},
 {"doc-fin-04","expense-policy","Submit expense claims within 30 days."}};
 std::string query="What should I do after credential exposure?";auto q=terms(query);
 struct Hit{int score;const Chunk*doc;};std::vector<Hit> hits;
 for(const auto&d:docs){auto words=terms(d.title+" "+d.text);int score=0;for(const auto&w:q)if(words.count(w))++score;if(score)hits.push_back({score,&d});}
 std::sort(hits.begin(),hits.end(),[](auto&a,auto&b){if(a.score!=b.score)return a.score>b.score;return a.doc->id<b.doc->id;});
 for(auto&h:hits)std::cout<<"["<<h.doc->id<<"] score="<<h.score<<" "<<h.doc->text<<"\n";
 std::cout<<"Lexical baseline only; production RAG adds vector retrieval and ACL filtering.\n";
}