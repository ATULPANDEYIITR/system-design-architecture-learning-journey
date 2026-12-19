CREATE TABLE IF NOT EXISTS short_urls(
 url_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 short_code VARCHAR(16) NOT NULL UNIQUE,
 long_url TEXT NOT NULL CHECK(long_url ~ '^https?://'),
 owner_id TEXT NOT NULL,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 expires_at TIMESTAMPTZ,
 is_active BOOLEAN NOT NULL DEFAULT TRUE);
CREATE INDEX IF NOT EXISTS idx_short_urls_active_code ON short_urls(short_code) WHERE is_active;
CREATE TABLE IF NOT EXISTS url_click_events(
 click_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 short_code VARCHAR(16) NOT NULL,clicked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 country_code CHAR(2),user_agent_class TEXT);
-- Redirect lookup: check expiry and active state before issuing Location.
SELECT long_url FROM short_urls WHERE short_code='cb' AND is_active
 AND (expires_at IS NULL OR expires_at>NOW());
-- Analytics is an asynchronous workload; aggregate without slowing the redirect path.
SELECT short_code,COUNT(*) clicks,DATE_TRUNC('hour',clicked_at) hour
FROM url_click_events WHERE clicked_at>NOW()-INTERVAL '7 days'
GROUP BY short_code,hour ORDER BY hour DESC,clicks DESC;
-- Rate-limit creation, block private/internal IP destinations and protect against phishing.