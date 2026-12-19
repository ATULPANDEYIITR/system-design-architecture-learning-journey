// Day 119 - Video Streaming: processing state machine and adaptive bitrate. Java 17.
import java.util.*;
public class day_119_video_streaming_platform{
 static final Map<String,Set<String>> ALLOWED=Map.of(
 "UPLOADED",Set.of("VALIDATED","FAILED"),"VALIDATED",Set.of("QUEUED","FAILED"),
 "QUEUED",Set.of("TRANSCODING","FAILED"),"TRANSCODING",Set.of("PACKAGED","FAILED"),
 "PACKAGED",Set.of("PUBLISHED","FAILED"),"PUBLISHED",Set.of(),"FAILED",Set.of("QUEUED"));
 record Rendition(String name,int bitrate){}
 static String transition(String current,String next){
  if(!ALLOWED.getOrDefault(current,Set.of()).contains(next))throw new IllegalArgumentException("illegal transition");
  return next;
 }
 static Rendition choose(List<Rendition> rs,int bandwidth){
  return rs.stream().filter(r->r.bitrate()<=bandwidth*.75)
   .max(Comparator.comparingInt(Rendition::bitrate)).orElse(null);
 }
 public static void main(String[]args){
  String state="UPLOADED";
  for(String next:List.of("VALIDATED","QUEUED","TRANSCODING","PACKAGED","PUBLISHED")){
   state=transition(state,next);System.out.println("asset-44: "+state);}
  List<Rendition> rs=List.of(new Rendition("360p",800),new Rendition("720p",2500),new Rendition("1080p",5000));
  for(int bw:new int[]{1200,4000,8000}){Rendition r=choose(rs,bw);System.out.println(bw+" kbps -> "+(r==null?"no safe rendition":r.name()));}
  System.out.println("A real player also uses buffer health and device decoding capabilities.");
 }
}