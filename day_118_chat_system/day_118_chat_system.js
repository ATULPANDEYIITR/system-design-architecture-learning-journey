"use strict";
// Day 118 - Chat System: per-room message ordering and duplicate suppression.
class ChatStore {
 constructor(){this.next=new Map();this.messages=new Map();this.keys=new Map();}
 send(room,sender,clientId,body){
  if(!room||!sender||!clientId||!body)throw new Error("required message fields are missing");
  const key=room+"|"+sender+"|"+clientId;
  if(this.keys.has(key))return this.keys.get(key);
  const sequence=(this.next.get(room)||0)+1;
  const message={room,sender,clientMessageId:clientId,sequence,body};
  this.next.set(room,sequence);this.keys.set(key,message);
  if(!this.messages.has(room))this.messages.set(room,[]);
  this.messages.get(room).push(message);return message;
 }
}
const chat=new ChatStore();
const first=chat.send("room-7","user-A","client-msg-A","Hello");
const retry=chat.send("room-7","user-A","client-msg-A","Hello");
const second=chat.send("room-7","user-B","client-msg-B","Hi");
console.log("first:",first);console.log("retry returns same:",retry);console.log("next sequence:",second.sequence);
console.log("Delivery and read receipts are separate from durable message acceptance.");
