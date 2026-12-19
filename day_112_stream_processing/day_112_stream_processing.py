from collections import defaultdict
from datetime import datetime, timedelta, timezone

EVENTS = [
 ("evt-1","payments",120,"2026-12-19T10:00:05+00:00"),
 ("evt-2","payments",80,"2026-12-19T10:00:20+00:00"),
 ("evt-3","payments",60,"2026-12-19T10:01:10+00:00"),
 ("evt-4","orders",200,"2026-12-19T10:00:40+00:00"),
 ("evt-5","payments",30,"2026-12-19T09:59:40+00:00")]

def window_start(ts, seconds=60):
    epoch=int(ts.timestamp())
    return datetime.fromtimestamp(epoch-epoch%seconds,tz=timezone.utc)

def aggregate(events, allowed_lateness=30):
    parsed=[(i,k,v,datetime.fromisoformat(t).astimezone(timezone.utc)) for i,k,v,t in events]
    watermark=max(row[3] for row in parsed)-timedelta(seconds=allowed_lateness)
    totals=defaultdict(int); late=[]
    for event_id,key,value,event_time in parsed:
        start=window_start(event_time)
        if event_time < watermark-timedelta(minutes=1):
            late.append(event_id); continue
        totals[(key,start)]+=value
    return totals,late,watermark

if __name__=="__main__":
    totals,late,watermark=aggregate(EVENTS)
    print("Event-time watermark:",watermark.isoformat())
    for (key,start),total in sorted(totals.items()): print(key,start.isoformat(),total)
    print("Late-event side output:",late)
    print("Watermarks estimate completeness; they are not proof that earlier data cannot arrive.")