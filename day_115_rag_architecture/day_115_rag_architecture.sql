CREATE TABLE IF NOT EXISTS knowledge_chunks(
 chunk_id TEXT PRIMARY KEY,document_title TEXT NOT NULL,body TEXT NOT NULL,access_group TEXT NOT NULL,
 document_version INT NOT NULL DEFAULT 1,updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 search_vector TSVECTOR GENERATED ALWAYS AS(to_tsvector('english',document_title||' '||body)) STORED);
INSERT INTO knowledge_chunks(chunk_id,document_title,body,access_group) VALUES
('doc-hr-01','leave-policy','Employees receive 20 days annual leave.','employees'),
('doc-it-02','vpn-guide','Use company VPN for internal systems.','employees'),
('doc-sec-03','incident-response','Report suspected credential exposure immediately.','security'),
('doc-fin-04','expense-policy','Submit expense claims within 30 days.','employees')
ON CONFLICT(chunk_id) DO NOTHING;
CREATE INDEX IF NOT EXISTS idx_knowledge_chunks_search ON knowledge_chunks USING GIN(search_vector);
-- Apply authorization filters in the retrieval query, not after context is sent to the model.
SELECT chunk_id,document_title,ts_rank(search_vector,plainto_tsquery('english','credential exposure')) score,body
FROM knowledge_chunks WHERE access_group IN('employees','security')
 AND search_vector @@ plainto_tsquery('english','credential exposure') ORDER BY score DESC LIMIT 3;
-- A vector index can store embeddings beside chunk_id, model_version and ACL metadata.