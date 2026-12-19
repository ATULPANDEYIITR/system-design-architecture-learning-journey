// Day 116 - LLM Application Architecture. Java 17 tenant cache and fallback.
import java.util.*;
public class day_116_llm_application_architecture {
 record Request(String tenant,String prompt,int estimatedTokens){}
 static Map<String,String> cache=new HashMap<>();
 static String key(Request r){return r.tenant()+"|"+r.prompt().trim().toLowerCase();}
 static String callModel(String model,String prompt){
  if(model.equals("primary"))throw new IllegalStateException("primary provider timeout");
  return model+" response to: "+prompt.substring(0,Math.min(40,prompt.length()));
 }
 static String handle(Request r){
  if(r.prompt().isBlank())return "REJECTED: empty prompt";
  if(r.estimatedTokens()>4000)return "REJECTED: token budget exceeded";
  String key=key(r);if(cache.containsKey(key))return "CACHE_HIT: "+cache.get(key);
  for(String model:List.of("primary","fallback")){
   try{String answer=callModel(model,r.prompt());cache.put(key,answer);return "OK "+model+": "+answer;}
   catch(RuntimeException e){System.out.println("attempt failed: "+e.getMessage());}
  }
  return "UNAVAILABLE";
 }
 public static void main(String[]args){
  for(Request r:List.of(new Request("tenant-A","Explain idempotency",900),
    new Request("tenant-A","Explain idempotency",900),new Request("tenant-B","Explain idempotency",900),
    new Request("tenant-A","long prompt",9000)))System.out.println(handle(r));
  System.out.println("Production needs output validation, quota controls and prompt versioning.");
 }
}