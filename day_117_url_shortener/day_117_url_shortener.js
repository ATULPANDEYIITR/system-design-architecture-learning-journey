"use strict";
// Day 117 - URL Shortener: reversible Base62 key encoding.
const ALPHABET="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
const BASE=BigInt(ALPHABET.length);
function encodeId(input){
 let value=BigInt(input);if(value<0n)throw new Error("identifier must be non-negative");
 if(value===0n)return ALPHABET[0];
 let code="";
 while(value>0n){const rem=Number(value%BASE);code=ALPHABET[rem]+code;value=value/BASE;}
 return code;
}
function decodeKey(code){
 if(!code)throw new Error("empty short code");
 let value=0n;
 for(const char of code){const digit=ALPHABET.indexOf(char);if(digit<0)throw new Error("invalid Base62 character");
  value=value*BASE+BigInt(digit);}
 return value;
}
for(const id of [1,62,125,987654]){const code=encodeId(id);console.log(id,code,decodeKey(code).toString());}
console.log("Use a database uniqueness constraint; encoding alone does not secure redirect destinations.");
