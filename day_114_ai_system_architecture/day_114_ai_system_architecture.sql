CREATE TABLE IF NOT EXISTS model_registry(
 model_name TEXT PRIMARY KEY,capability TEXT NOT NULL,max_context_tokens INT NOT NULL CHECK(max_context_tokens>0),
 p95_latency_ms INT NOT NULL CHECK(p95_latency_ms>=0),cost_per_1k_tokens NUMERIC(10,4) NOT NULL CHECK(cost_per_1k_tokens>=0),
 healthy BOOLEAN NOT NULL,model_version TEXT NOT NULL);
INSERT INTO model_registry VALUES
('small-fast','classification',4096,180,.20,TRUE,'v1'),('balanced','general',16000,450,.80,TRUE,'v3'),
('large-reasoning','reasoning',64000,1100,3.50,TRUE,'v2'),('offline-model','general',32000,300,.50,FALSE,'v1')
ON CONFLICT(model_name) DO UPDATE SET healthy=EXCLUDED.healthy;
-- Example request: general task, 8k input tokens, 600 ms latency limit.
SELECT model_name,model_version,cost_per_1k_tokens,p95_latency_ms FROM model_registry
WHERE capability='general' AND healthy AND max_context_tokens>=8000 AND p95_latency_ms<=600
ORDER BY cost_per_1k_tokens LIMIT 1;
-- Production registries should also store modality, evaluation scores, region and rollout status.