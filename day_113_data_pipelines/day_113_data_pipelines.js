"use strict";
const tasks={extract_orders:[],validate_orders:["extract_orders"],deduplicate_orders:["validate_orders"],
 build_daily_sales:["deduplicate_orders"],publish_metrics:["build_daily_sales"],extract_customers:[],
 join_customers:["deduplicate_orders","extract_customers"]};
function executionOrder(graph){
 const indegree={},children={};
 for(const [task,deps] of Object.entries(graph)){indegree[task]=deps.length;children[task]=[];}
 for(const [task,deps] of Object.entries(graph))for(const dep of deps){
  if(!(dep in graph))throw new Error("unknown dependency "+dep);
  children[dep].push(task);
 }
 const ready=Object.keys(indegree).filter(k=>indegree[k]===0).sort(),order=[];
 while(ready.length){const current=ready.shift();order.push(current);
  for(const child of children[current].sort()){indegree[child]--;if(indegree[child]===0)ready.push(child);}}
 if(order.length!==Object.keys(graph).length)throw new Error("dependency cycle detected");
 return order;
}
executionOrder(tasks).forEach((t,i)=>console.log(i+1,t));
console.log("Independent tasks may execute in parallel; dependencies must finish first.");