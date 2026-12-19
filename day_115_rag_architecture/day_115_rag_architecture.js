"use strict";
// Day 115 - lexical RAG baseline. Preserve source IDs for citation traceability.
const chunks=[
 {id:"doc-hr-01",title:"leave-policy",text:"Employees receive 20 days annual leave."},
 {id:"doc-it-02",title:"vpn-guide",text:"Use company VPN for internal systems."},
 {id:"doc-sec-03",title:"incident-response",text:"Report suspected credential exposure immediately."},
 {id:"doc-fin-04",title:"expense-policy",text:"Submit expense claims within 30 days."}];
const terms=s=>(s.toLowerCase().match(/[a-z0-9]+/g)||[]);
function retrieve(query,docs,k=3){
 const q=new Set(terms(query));
 return docs.map(d=>({score:[...q].filter(t=>terms(d.title+" "+d.text).includes(t)).length,
  sourceId:d.id,title:d.title,passage:d.text}))
 .filter(x=>x.score>0).sort((a,b)=>b.score-a.score||a.sourceId.localeCompare(b.sourceId)).slice(0,k);
}
const query="What should I do after credential exposure?";
for(const r of retrieve(query,chunks))console.log("["+r.sourceId+"]",r.score,r.passage);
console.log("Production RAG adds embeddings, access filters, ANN search and reranking.");