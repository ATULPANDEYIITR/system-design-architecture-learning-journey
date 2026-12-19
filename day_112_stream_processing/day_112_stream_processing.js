"use strict";
const events=[
 ["evt-1","payments",120,"2026-12-19T10:00:05Z"],
 ["evt-2","payments",80,"2026-12-19T10:00:20Z"],
 ["evt-3","payments",60,"2026-12-19T10:01:10Z"],
 ["evt-4","orders",200,"2026-12-19T10:00:40Z"],
 ["evt-5","payments",30,"2026-12-19T09:59:40Z"]];
function windowStart(date,seconds=60){const n=Math.floor(date.getTime()/1000);return new Date((n-n%seconds)*1000);}
function aggregate(rows,allowedLateness=30){
 const parsed=rows.map(([id,key,value,time])=>({id,key,value,time:new Date(time)}));
 const maxTime=Math.max(...parsed.map(e=>e.time.getTime()));
 const watermark=maxTime-allowedLateness*1000,totals=new Map(),late=[];
 for(const e of parsed){
  if(e.time.getTime()<watermark-60000){late.push(e.id);continue;}
  const start=windowStart(e.time).toISOString(),key=e.key+"|"+start;
  totals.set(key,(totals.get(key)||0)+e.value);
 }
 return {totals,late,watermark:new Date(watermark)};
}
const r=aggregate(events);
console.log("Watermark:",r.watermark.toISOString());
for(const [key,value] of r.totals)console.log(key,value);
console.log("Late side output:",r.late);
console.log("Watermarks estimate completeness; late-event policy must be explicit.");