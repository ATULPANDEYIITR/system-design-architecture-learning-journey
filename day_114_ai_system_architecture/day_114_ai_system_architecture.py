"""Day 114 - AI System Architecture: route requests to an eligible inference model."""
from dataclasses import dataclass
@dataclass(frozen=True)
class Model:
 name:str;capability:str;max_context:int;p95_ms:int;cost:float;healthy:bool
MODELS=[Model("small-fast","classification",4096,180,.20,True),
 Model("balanced","general",16000,450,.80,True),
 Model("large-reasoning","reasoning",64000,1100,3.50,True),
 Model("offline-model","general",32000,300,.50,False)]
def route(models,capability,tokens,latency_budget):
 eligible=[m for m in models if m.healthy and m.capability==capability
           and tokens<=m.max_context and m.p95_ms<=latency_budget]
 return min(eligible,key=lambda m:m.cost) if eligible else None
if __name__=="__main__":
 for cap,tokens,budget in [("classification",1200,250),("general",8000,600),
                           ("reasoning",20000,900),("general",20000,500)]:
  m=route(MODELS,cap,tokens,budget)
  print(m.name if m else "NO_CAPACITY",cap,tokens,budget)
 print("Production routing also enforces safety, tenant quotas and model-version policy.")