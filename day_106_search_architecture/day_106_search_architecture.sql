-- PostgreSQL
-- File: distributed_search.sql
--
-- Distributed search architecture using:
-- 1. Document storage
-- 2. Shard assignment
-- 3. PostgreSQL inverted index using GIN
-- 4. Full-text query execution
-- 5. Ranked result aggregation

BEGIN;

CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE TABLE IF NOT EXISTS search_documents (
    document_id BIGINT PRIMARY KEY,
    shard_id INTEGER NOT NULL,
    title TEXT NOT NULL,
    content TEXT NOT NULL,

    search_vector TSVECTOR GENERATED ALWAYS AS (
        setweight(
            to_tsvector('english', coalesce(title, '')),
            'A'
        )
        ||
        setweight(
            to_tsvector('english', coalesce(content, '')),
            'B'
        )
    ) STORED,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_document_id
        CHECK (document_id >= 0),

    CONSTRAINT valid_shard_id
        CHECK (shard_id >= 0),

    CONSTRAINT nonempty_document
        CHECK (
            length(trim(title)) > 0
            OR length(trim(content)) > 0
        )
);

-- GIN creates an inverted index over document terms.
CREATE INDEX IF NOT EXISTS idx_search_documents_gin
    ON search_documents USING GIN (search_vector);

-- Supports shard-based filtering.
CREATE INDEX IF NOT EXISTS idx_search_documents_shard
    ON search_documents (shard_id);

-- Supports deterministic result ordering.
CREATE INDEX IF NOT EXISTS idx_search_documents_id
    ON search_documents (document_id);

-- Document insertion with deterministic shard assignment.
CREATE OR REPLACE FUNCTION add_search_document(
    p_document_id BIGINT,
    p_title TEXT,
    p_content TEXT,
    p_shard_count INTEGER DEFAULT 3
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_document_id IS NULL OR p_document_id < 0 THEN
        RAISE EXCEPTION 'Invalid document ID';
    END IF;

    IF p_title IS NULL OR p_content IS NULL THEN
        RAISE EXCEPTION 'Title and content cannot be NULL';
    END IF;

    IF p_shard_count IS NULL OR p_shard_count < 1 THEN
        RAISE EXCEPTION 'Shard count must be positive';
    END IF;

    IF length(trim(p_title)) = 0
       AND length(trim(p_content)) = 0 THEN
        RAISE EXCEPTION 'Document cannot be empty';
    END IF;

    INSERT INTO search_documents (
        document_id,
        shard_id,
        title,
        content
    )
    VALUES (
        p_document_id,
        (p_document_id % p_shard_count)::INTEGER,
        p_title,
        p_content
    );
END;
$$;

-- Search across all logical shards.
-- plainto_tsquery safely converts ordinary text into a query.
-- ts_rank_cd provides PostgreSQL's built-in relevance ranking.

CREATE OR REPLACE FUNCTION distributed_search(
    p_query TEXT,
    p_limit INTEGER DEFAULT 10
)
RETURNS TABLE (
    document_id BIGINT,
    shard_id INTEGER,
    title TEXT,
    relevance REAL
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    search_query TSQUERY;
BEGIN
    IF p_query IS NULL OR length(trim(p_query)) = 0 THEN
        RAISE EXCEPTION 'Search query cannot be empty';
    END IF;

    IF p_limit IS NULL OR p_limit < 1 OR p_limit > 1000 THEN
        RAISE EXCEPTION 'Limit must be between 1 and 1000';
    END IF;

    search_query := plainto_tsquery('english', p_query);

    IF numnode(search_query) = 0 THEN
        RAISE EXCEPTION 'Query contains no searchable terms';
    END IF;

    RETURN QUERY
    SELECT
        d.document_id,
        d.shard_id,
        d.title,
        ts_rank_cd(
            d.search_vector,
            search_query,
            32
        ) AS relevance
    FROM search_documents AS d
    WHERE d.search_vector @@ search_query
    ORDER BY
        relevance DESC,
        d.document_id ASC
    LIMIT p_limit;
END;
$$;

-- Sample documents.
-- ON CONFLICT makes the demonstration repeatable.

SELECT add_search_document(
    1,
    'Distributed Search',
    'Distributed search systems use multiple shards to process large document collections.'
)
ON CONFLICT DO NOTHING;

SELECT add_search_document(
    2,
    'Inverted Index',
    'An inverted index maps terms to documents and supports efficient information retrieval.'
)
ON CONFLICT DO NOTHING;

SELECT add_search_document(
    3,
    'Elasticsearch Architecture',
    'Elasticsearch distributes inverted indexes across nodes using shards and replicas.'
)
ON CONFLICT DO NOTHING;

SELECT add_search_document(
    4,
    'Search Optimization',
    'Search engines use ranking algorithms and indexing to improve retrieval performance.'
)
ON CONFLICT DO NOTHING;

SELECT add_search_document(
    5,
    'Distributed Systems',
    'Distributed systems provide scalability and fault tolerance through multiple nodes.'
)
ON CONFLICT DO NOTHING;

-- Execute distributed search.
SELECT *
FROM distributed_search('distributed search', 10);

-- Inspect shard distribution.
SELECT
    shard_id,
    COUNT(*) AS document_count
FROM search_documents
GROUP BY shard_id
ORDER BY shard_id;

-- Inspect the query execution plan.
EXPLAIN (ANALYZE, BUFFERS)
SELECT
    document_id,
    title
FROM search_documents
WHERE search_vector @@
      plainto_tsquery('english', 'distributed search');

COMMIT;
