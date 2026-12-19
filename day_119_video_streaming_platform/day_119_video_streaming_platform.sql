CREATE TABLE IF NOT EXISTS video_assets(
 asset_id TEXT PRIMARY KEY,owner_id TEXT NOT NULL,source_uri TEXT NOT NULL,
 processing_state TEXT NOT NULL CHECK(processing_state IN('UPLOADED','VALIDATED','QUEUED','TRANSCODING','PACKAGED','PUBLISHED','FAILED')),
 duration_seconds INT CHECK(duration_seconds>0),created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
CREATE TABLE IF NOT EXISTS video_renditions(
 asset_id TEXT REFERENCES video_assets(asset_id),resolution TEXT NOT NULL,
 bitrate_kbps INT NOT NULL CHECK(bitrate_kbps>0),object_uri TEXT NOT NULL,
 PRIMARY KEY(asset_id,resolution));
CREATE TABLE IF NOT EXISTS playback_events(
 event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,asset_id TEXT REFERENCES video_assets(asset_id),
 rendition TEXT,cdn_pop TEXT,buffering_ms INT NOT NULL DEFAULT 0,occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
INSERT INTO video_assets(asset_id,owner_id,source_uri,processing_state,duration_seconds)
VALUES('asset-44','user-9','s3://origin/source.mp4','PUBLISHED',720) ON CONFLICT DO NOTHING;
INSERT INTO video_renditions VALUES
('asset-44','360p',800,'s3://origin/asset-44/360p.m3u8'),
('asset-44','720p',2500,'s3://origin/asset-44/720p.m3u8'),
('asset-44','1080p',5000,'s3://origin/asset-44/1080p.m3u8') ON CONFLICT DO NOTHING;
-- Return rendition candidates; the client chooses based on measured bandwidth and buffer state.
SELECT resolution,bitrate_kbps,object_uri FROM video_renditions
WHERE asset_id='asset-44' AND bitrate_kbps <= 3000 ORDER BY bitrate_kbps;
-- Operational view: identify high-buffering CDN paths.
SELECT cdn_pop,AVG(buffering_ms) avg_buffering_ms,COUNT(*) sessions
FROM playback_events WHERE occurred_at>NOW()-INTERVAL '1 day'
GROUP BY cdn_pop ORDER BY avg_buffering_ms DESC;
