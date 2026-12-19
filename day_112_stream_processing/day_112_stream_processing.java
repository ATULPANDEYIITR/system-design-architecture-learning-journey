// Java 17 event-time tumbling window aggregation.
import java.time.Instant;
import java.util.*;
public class day_112_stream_processing{
 record Event(String id,String key,int value,Instant time){}
 static long windowStart(Instant t){long s=t.getEpochSecond();return s-s%60;}
 public static void main(String[]args){
  List<Event> events=List.of(
   new Event("evt-1","payments",120,Instant.parse("2026-12-19T10:00:05Z")),
   new Event("evt-2","payments",80,Instant.parse("2026-12-19T10:00:20Z")),
   new Event("evt-3","payments",60,Instant.parse("2026-12-19T10:01:10Z")),
   new Event("evt-4","orders",200,Instant.parse("2026-12-19T10:00:40Z")),
   new Event("evt-5","payments",30,Instant.parse("2026-12-19T09:59:40Z")));
  Instant max=events.stream().map(Event::time).max(Instant::compareTo).orElseThrow();
  Instant watermark=max.minusSeconds(30);Map<String,Integer> totals=new TreeMap<>();
  for(Event e:events){if(e.time().isBefore(watermark.minusSeconds(60))){System.out.println("late: "+e.id());continue;}
   String key=e.key()+"|"+Instant.ofEpochSecond(windowStart(e.time()));totals.merge(key,e.value(),Integer::sum);}
  System.out.println("watermark="+watermark);totals.forEach((k,v)->System.out.println(k+" "+v));
  System.out.println("Watermarks estimate completeness; late-event policy must be explicit.");
 }
}