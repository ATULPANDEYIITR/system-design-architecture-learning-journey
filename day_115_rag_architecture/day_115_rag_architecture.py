"""Day 115 - RAG Architecture: lexical retrieval baseline with traceable citations."""
import re
CHUNKS=[
 {"id":"doc-hr-01","title":"leave-policy","text":"Employees receive 20 days annual leave."},
 {"id":"doc-it-02","title":"vpn-guide","text":"Use company VPN for internal systems."},
 {"id":"doc-sec-03","title":"incident-response","text":"Report suspected credential exposure immediately."},
 {"id":"doc-fin-04","title":"expense-policy","text":"Submit expense claims within 30 days."}]
def terms(text):return set(re.findall(r"[a-z0-9]+",text.lower()))
def retrieve(query,chunks,top_k=3):
 q=terms(query);scored=[]
 for c in chunks:
  score=len(q & terms(c["title"]+" "+c["text"]))
  if score:scored.append((score,c))
 return [{"score":s,"source_id":c["id"],"title":c["title"],"passage":c["text"]}
         for s,c in sorted(scored,key=lambda p:(-p[0],p[1]["id"]))[:top_k]]
if __name__=="__main__":
 query="What should I do after credential exposure?"
 for r in retrieve(query,CHUNKS):print(f"[{r['source_id']}] score={r['score']} {r['passage']}")
 print("Lexical baseline only. Production RAG adds embeddings, ACL filters, ANN and reranking.")