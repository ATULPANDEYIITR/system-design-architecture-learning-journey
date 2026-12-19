// Java 17 DAG pipeline scheduler using Kahn's topological sort.
import java.util.*;
public class day_113_data_pipelines{
 static List<String> schedule(Map<String,List<String>> graph){
  Map<String,Integer> indegree=new HashMap<>();Map<String,List<String>> children=new HashMap<>();
  for(var e:graph.entrySet()){indegree.put(e.getKey(),e.getValue().size());children.put(e.getKey(),new ArrayList<>());}
  for(var e:graph.entrySet())for(String dep:e.getValue()){
   if(!graph.containsKey(dep))throw new IllegalArgumentException("unknown dependency "+dep);
   children.get(dep).add(e.getKey());}
  Queue<String> ready=new ArrayDeque<>();indegree.forEach((k,v)->{if(v==0)ready.add(k);});
  List<String> order=new ArrayList<>();
  while(!ready.isEmpty()){String current=ready.remove();order.add(current);
   for(String child:children.get(current))if(indegree.merge(child,-1,Integer::sum)==0)ready.add(child);}
  if(order.size()!=graph.size())throw new IllegalStateException("dependency cycle detected");return order;
 }
 public static void main(String[]args){
  Map<String,List<String>> tasks=new LinkedHashMap<>();
  tasks.put("extract_orders",List.of());tasks.put("validate_orders",List.of("extract_orders"));
  tasks.put("deduplicate_orders",List.of("validate_orders"));tasks.put("build_daily_sales",List.of("deduplicate_orders"));
  tasks.put("publish_metrics",List.of("build_daily_sales"));tasks.put("extract_customers",List.of());
  tasks.put("join_customers",List.of("deduplicate_orders","extract_customers"));
  List<String> result=schedule(tasks);for(int i=0;i<result.size();i++)System.out.println((i+1)+" "+result.get(i));
 }
}