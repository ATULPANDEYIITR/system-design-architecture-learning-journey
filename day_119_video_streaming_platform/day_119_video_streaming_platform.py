"""Day 119 - Video Streaming: processing state machine and adaptive bitrate selection."""
from dataclasses import dataclass

ALLOWED = {
 "UPLOADED":{"VALIDATED","FAILED"},
 "VALIDATED":{"QUEUED","FAILED"},
 "QUEUED":{"TRANSCODING","FAILED"},
 "TRANSCODING":{"PACKAGED","FAILED"},
 "PACKAGED":{"PUBLISHED","FAILED"},
 "PUBLISHED":set(),"FAILED":{"QUEUED"}
}
@dataclass(frozen=True)
class Rendition:
 name:str
 bitrate_kbps:int
 width:int
 height:int

RENDITIONS=[Rendition("360p",800,640,360),Rendition("720p",2500,1280,720),
            Rendition("1080p",5000,1920,1080)]

def transition(current, target):
 if target not in ALLOWED[current]:
  raise ValueError(f"illegal media state transition: {current} -> {target}")
 return target

def choose_rendition(available_bandwidth_kbps, headroom=0.75):
 budget=available_bandwidth_kbps*headroom
 eligible=[r for r in RENDITIONS if r.bitrate_kbps<=budget]
 return max(eligible,key=lambda r:r.bitrate_kbps) if eligible else None

if __name__=="__main__":
 state="UPLOADED"
 for next_state in ["VALIDATED","QUEUED","TRANSCODING","PACKAGED","PUBLISHED"]:
  state=transition(state,next_state);print("asset-44:",state)
 for bandwidth in (1200,4000,8000):
  r=choose_rendition(bandwidth)
  print(bandwidth,"kbps ->",r.name if r else "no safe rendition")
 print("A real player continuously adapts using measured throughput and buffer health.")
