// Day 118 - Chat System: idempotent send and per-conversation sequence. Java 17.
import java.util.*;
public class day_118_chat_system {
 record Message(String room,String sender,String clientId,String body,int sequence){}
 static class ChatStore{
  Map<String,Integer> next=new HashMap<>();
  Map<String,Message> dedupe=new HashMap<>();
  Map<String,List<Message>> history=new HashMap<>();
  Message send(String room,String sender,String clientId,String body){
   if(room.isBlank()||sender.isBlank()||clientId.isBlank()||body.isBlank())throw new IllegalArgumentException("missing field");
   String key=room+"|"+sender+"|"+clientId;
   if(dedupe.containsKey(key))return dedupe.get(key);
   int seq=next.getOrDefault(room,0)+1;next.put(room,seq);
   Message m=new Message(room,sender,clientId,body,seq);dedupe.put(key,m);
   history.computeIfAbsent(room,k->new ArrayList<>()).add(m);return m;
  }
 }
 public static void main(String[]args){
  ChatStore c=new ChatStore();Message a=c.send("room-7","user-A","client-msg-A","Hello");
  Message retry=c.send("room-7","user-A","client-msg-A","Hello");
  Message b=c.send("room-7","user-B","client-msg-B","Hi");
  System.out.println("first="+a.sequence()+" retry="+retry.sequence()+" next="+b.sequence());
  System.out.println("Delivered receipt and read receipt represent different states.");
 }
}