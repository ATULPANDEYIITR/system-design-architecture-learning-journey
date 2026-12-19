// Day 117 - URL Shortener: reversible Base62 encoding. C++17.
#include <iostream>
#include <stdexcept>
#include <string>
const std::string alphabet="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
std::string encodeId(unsigned long long value){
 if(value==0)return "0";std::string out;
 while(value){out=alphabet[value%62]+out;value/=62;}return out;
}
unsigned long long decodeKey(const std::string&key){
 if(key.empty())throw std::invalid_argument("empty short code");
 unsigned long long value=0;
 for(char c:key){auto pos=alphabet.find(c);if(pos==std::string::npos)throw std::invalid_argument("invalid Base62 character");
  if(value>(~0ULL-static_cast<unsigned long long>(pos))/62)throw std::overflow_error("identifier overflow");
  value=value*62+pos;}
 return value;
}
int main(){for(auto id:{1ULL,62ULL,125ULL,987654ULL}){auto code=encodeId(id);
 std::cout<<id<<" -> "<<code<<" -> "<<decodeKey(code)<<"\n";}
 std::cout<<"A unique database key and destination safety checks are still required.\n";
}