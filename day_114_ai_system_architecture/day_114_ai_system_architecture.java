// Day 114 - AI system model router. Java 17.
import java.util.*;
public class day_114_ai_system_architecture{
 record Model(String name,String capability,int context,int p95,double cost,boolean healthy){}
 record Request(String capability,int tokens,int budget){}
 static Optional<Model> route(List<Model> models,Request r){return models.stream()
  .filter(m->m.healthy()&&m.capability().equals(r.capability()))
  .filter(m->r.tokens()<=m.context()&&m.p95()<=r.budget())
  .min(Comparator.comparingDouble(Model::cost));}
 public static void main(String[]args){
  List<Model> models=List.of(new Model("small-fast","classification",4096,180,.2,true),
   new Model("balanced","general",16000,450,.8,true),new Model("large-reasoning","reasoning",64000,1100,3.5,true),
   new Model("offline-model","general",32000,300,.5,false));
  List<Request> requests=List.of(new Request("classification",1200,250),new Request("general",8000,600),
   new Request("reasoning",20000,900),new Request("general",20000,500));
  for(Request r:requests)System.out.println(route(models,r).map(Model::name).orElse("NO_CAPACITY")+" "+r.capability()+" "+r.tokens());
  System.out.println("Production routing needs safety, privacy and version policy.");
 }
}