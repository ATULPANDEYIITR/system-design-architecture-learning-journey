"use strict";
// Day 119 - Video Streaming: legal processing transitions and adaptive bitrate.
const allowed={
 UPLOADED:["VALIDATED","FAILED"],VALIDATED:["QUEUED","FAILED"],QUEUED:["TRANSCODING","FAILED"],
 TRANSCODING:["PACKAGED","FAILED"],PACKAGED:["PUBLISHED","FAILED"],PUBLISHED:[],FAILED:["QUEUED"]
};
const renditions=[{name:"360p",bitrate:800},{name:"720p",bitrate:2500},{name:"1080p",bitrate:5000}];
function transition(current,next){
 if(!allowed[current]||!allowed[current].includes(next))throw new Error("illegal transition "+current+" -> "+next);
 return next;
}
function chooseRendition(bandwidthKbps,headroom=.75){
 return renditions.filter(r=>r.bitrate<=bandwidthKbps*headroom).sort((a,b)=>b.bitrate-a.bitrate)[0]||null;
}
let state="UPLOADED";
for(const next of ["VALIDATED","QUEUED","TRANSCODING","PACKAGED","PUBLISHED"]){
 state=transition(state,next);console.log("asset-44:",state);
}
for(const bw of [1200,4000,8000]){
 const r=chooseRendition(bw);console.log(bw,"kbps ->",r?r.name:"no safe rendition");
}
console.log("A real player adapts continuously using throughput and buffer measurements.");
