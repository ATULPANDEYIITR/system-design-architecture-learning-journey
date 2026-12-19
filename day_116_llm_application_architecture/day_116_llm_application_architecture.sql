CREATE TABLE IF NOT EXISTS llm_request_log(
 request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),tenant_id TEXT NOT NULL,
 prompt_version TEXT NOT NULL,model_name TEXT,status TEXT NOT NULL,
 input_tokens INT NOT NULL CHECK(input_tokens>=0),output_tokens INT CHECK(output_tokens>=0),
 latency_ms INT CHECK(latency_ms>=0),cache_hit BOOLEAN NOT NULL DEFAULT FALSE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
CREATE TABLE IF NOT EXISTS llm_response_cache(
 tenant_id TEXT NOT NULL,cache_key TEXT NOT NULL,prompt_version TEXT NOT NULL,
 model_version TEXT NOT NULL,response JSONB NOT NULL,expires_at TIMESTAMPTZ NOT NULL,
 PRIMARY KEY(tenant_id,cache_key,prompt_version));
-- Tenant-scoped lookup prevents response reuse across tenant boundaries.
SELECT response FROM llm_response_cache
WHERE tenant_id='tenant-A' AND cache_key='normalized-prompt-hash'
 AND prompt_version='v1' AND expires_at>NOW();
-- Inspect reliability and spend indicators.
SELECT model_name,status,COUNT(*) requests,SUM(input_tokens) input_tokens,
       AVG(latency_ms) average_latency_ms
FROM llm_request_log WHERE created_at>NOW()-INTERVAL '1 day'
GROUP BY model_name,status ORDER BY requests DESC;
-- Provider calls, cache writes and usage records should be correlated with trace IDs.
