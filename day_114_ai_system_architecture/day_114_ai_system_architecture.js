"use strict";
const models=[
 {name:"small-fast",capability:"classification",context:4096,p95:180,cost:.20,healthy:true},
 {name:"balanced",capability:"general",context:16000,p95:450,cost:.80,healthy:true},
 {name:"large-reasoning",capability:"reasoning",context:64000,p95:1100,cost:3.50,healthy:true},
 {name:"offline-model",capability:"general",context:32000,p95:300,cost:.50,healthy:false}];
function route(list,cap,tokens,budget){
 return list.filter(m=>m.healthy&&m.capability===cap&&tokens<=m.context&&m.p95<=budget)
  .sort((a,b)=>a.cost-b.cost)[0]||null;
}
for(const [cap,tokens,budget] of [["classification",1200,250],["general",8000,600],
 ["reasoning",20000,900],["general",20000,500]]){
 const m=route(models,cap,tokens,budget);console.log(m?m.name:"NO_CAPACITY",cap,tokens,budget);
}
console.log("Production routing needs safety, tenant quotas and model version controls.");