CREATE TABLE IF NOT EXISTS stream_events(
 event_id TEXT PRIMARY KEY,event_key TEXT NOT NULL,metric_value BIGINT NOT NULL,
 event_time TIMESTAMPTZ NOT NULL,ingested_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
INSERT INTO stream_events(event_id,event_key,metric_value,event_time) VALUES
('evt-1','payments',120,'2026-12-19T10:00:05Z'),('evt-2','payments',80,'2026-12-19T10:00:20Z'),
('evt-3','payments',60,'2026-12-19T10:01:10Z'),('evt-4','orders',200,'2026-12-19T10:00:40Z'),
('evt-5','payments',30,'2026-12-19T09:59:40Z') ON CONFLICT(event_id) DO NOTHING;
-- One-minute event-time tumbling windows.
SELECT event_key,date_bin(INTERVAL '1 minute',event_time,TIMESTAMPTZ '2000-01-01') window_start,
 COUNT(*) event_count,SUM(metric_value) value_sum
FROM stream_events GROUP BY event_key,window_start ORDER BY window_start,event_key;
-- A simplified watermark estimate, max event time minus the 30-second grace period.
WITH w AS(SELECT MAX(event_time)-INTERVAL '30 seconds' watermark FROM stream_events)
SELECT e.event_id,e.event_time,w.watermark,
 CASE WHEN e.event_time<w.watermark-INTERVAL '1 minute' THEN 'LATE_SIDE_OUTPUT' ELSE 'ON_TIME_OR_WITHIN_GRACE' END disposition
FROM stream_events e CROSS JOIN w ORDER BY e.event_time;