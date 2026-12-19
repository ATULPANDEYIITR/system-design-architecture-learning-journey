// Day 115 - RAG lexical retrieval baseline. Java 17.
import java.util.*;
public class day_115_rag_architecture{
 record Chunk(String id,String title,String text){} record Hit(int score,Chunk chunk){}
 static Set<String> terms(String value){Set<String>s=new HashSet<>();for(String t:value.toLowerCase().split("[^a-z0-9]+"))if(!t.isBlank())s.add(t);return s;}
 static List<Hit> retrieve(String query,List<Chunk> docs,int k){
  Set<String> q=terms(query);List<Hit> hits=new ArrayList<>();
  for(Chunk d:docs){Set<String>w=terms(d.title()+" "+d.text());int score=(int)q.stream().filter(w::contains).count();if(score>0)hits.add(new Hit(score,d));}
  hits.sort(Comparator.comparingInt(Hit::score).reversed().thenComparing(h->h.chunk().id()));
  return hits.stream().limit(k).toList();
 }
 public static void main(String[]args){
  List<Chunk> docs=List.of(new Chunk("doc-hr-01","leave-policy","Employees receive 20 days annual leave."),
   new Chunk("doc-it-02","vpn-guide","Use company VPN for internal systems."),
   new Chunk("doc-sec-03","incident-response","Report suspected credential exposure immediately."),
   new Chunk("doc-fin-04","expense-policy","Submit expense claims within 30 days."));
  for(Hit h:retrieve("What should I do after credential exposure?",docs,3))
   System.out.println("["+h.chunk().id()+"] score="+h.score()+" "+h.chunk().text());
  System.out.println("Production RAG adds embeddings, ANN, ACL filters, reranking and citation checks.");
 }
}