# Search Architecture: Inverted Indexes, Elasticsearch and Distributed Search

## 1. Problem statement

Search architecture provides an efficient mechanism for storing, indexing, retrieving, and ranking documents.

Searching every document sequentially becomes expensive as the collection grows. A search engine therefore uses an inverted index to map individual terms to the documents containing those terms.

For example:

Documents:

- Document 1: Distributed Search
- Document 2: Inverted Index
- Document 3: Elasticsearch Architecture

An inverted index maintains term-to-document mappings:

| Term | Document IDs |
|---|---|
| distributed | 1 |
| search | 1 |
| inverted | 2 |
| index | 2 |
| elasticsearch | 3 |
| architecture | 3 |

The search engine uses these mappings to locate relevant documents without scanning the entire collection.

This project implements a small distributed search architecture using five independent technologies:

1. Python 3
2. JavaScript (Node.js)
3. C++17
4. Java 17
5. PostgreSQL

All implementations use the same sample documents and search problem.

## 2. Architecture overview

The architecture consists of five logical stages.

### Document ingestion

Documents contain:

- Unique document ID
- Title
- Content

The ingestion process validates each document, tokenizes its text, calculates term frequencies, and assigns it to a logical shard.

### Tokenization

The implementations:

- Convert text to lowercase.
- Extract alphanumeric tokens.
- Calculate term frequencies.
- Remove duplicate query terms.

The same tokenization approach is used across the four application-language implementations.

### Inverted indexing

Each shard maintains an inverted index.

The structure is:

Term → Document ID → Term Frequency

For example:

distributed → {1: 2, 5: 1}

This structure provides direct access to documents containing a particular term.

### Distributed sharding

Documents are assigned to shards using:

shard_id = document_id % shard_count

With three shards:

| Document ID | Shard |
|---|---|
| 1 | 1 |
| 2 | 2 |
| 3 | 0 |
| 4 | 1 |
| 5 | 2 |

Each shard maintains its own documents and inverted index.

The search coordinator collects posting lists from all shards and combines their results.

### Query processing and ranking

The search implementation supports Boolean AND queries.

A document must contain every distinct query term to qualify as a match.

For example:

Query: distributed search

A document containing both terms is eligible. A document containing only one term is excluded.

The four application-language implementations use BM25 for relevance scoring.

## 3. BM25 ranking algorithm

BM25 is a probabilistic ranking function widely used in information retrieval.

The implementation uses:

\[
BM25(D,Q)=\sum_{t\in Q} IDF(t)\cdot
\frac{f(t,D)(k_1+1)}
{f(t,D)+k_1(1-b+b\frac{|D|}{avgdl})}
\]

Where:

- D = Document
- Q = Search query
- f(t,D) = Frequency of term t in document D
- |D| = Document length
- avgdl = Average document length
- k1 = Term-frequency saturation parameter
- b = Document-length normalization parameter

The implementation uses:

- k1 = 1.5
- b = 0.75

Inverse document frequency is calculated as:

\[
IDF(t)=\ln\left(1+
\frac{N-df(t)+0.5}{df(t)+0.5}
\right)
\]

Where:

- N = Total indexed documents
- df(t) = Number of documents containing term t

The coordinator collects global document frequencies before calculating BM25 scores.

This ensures that scoring uses collection-wide statistics rather than isolated shard statistics.

## 4. Python implementation

File: distributed_search.py

Python uses:

- defaultdict for inverted-index storage.
- Counter for term-frequency calculations.
- Dataclasses for document representation.
- Sets for Boolean intersection.
- Math for BM25 ranking.
- Regular expressions for tokenization.

The SearchEngine class manages document ingestion, shard assignment, indexing, query execution, and ranking.

Run:

python distributed_search.py

Custom query:

python distributed_search.py distributed systems

Expected behavior:

The program prints matching document IDs, shard assignments, relevance scores, and document titles.

## 5. JavaScript implementation

File: distributed_search.js

The Node.js implementation uses:

- Map for document storage.
- Map-based inverted indexes.
- Set for Boolean query intersection.
- Regular expressions for tokenization.
- Math.log for BM25 scoring.
- Array sorting for ranking.

The implementation uses native JavaScript features and requires no external packages.

Run:

node distributed_search.js

Custom query:

node distributed_search.js distributed systems

The module also exports SearchEngine for reuse in other Node.js applications.

## 6. C++17 implementation

File: distributed_search.cpp

The C++ implementation uses:

- unordered_map for document and posting storage.
- vector for shard management.
- set for unique query terms and intersections.
- STL algorithms for result sorting.
- Regular expressions are avoided in favor of efficient character-based tokenization.
- Exceptions for invalid input and duplicate documents.

Compile:

g++ -std=c++17 -O2 -Wall -Wextra -pedantic distributed_search.cpp -o distributed_search

Run:

./distributed_search

Custom query:

./distributed_search distributed systems

The program uses standard C++17 functionality without third-party dependencies.

## 7. Java 17 implementation

File: DistributedSearch.java

The Java implementation uses:

- HashMap for document and posting storage.
- ArrayList for shard management.
- HashSet for Boolean intersection.
- LinkedHashSet for duplicate-term removal.
- Comparator for relevance sorting.
- Pattern and Matcher for tokenization.
- Objects for null validation.

Compile:

javac DistributedSearch.java

Run:

java DistributedSearch

Custom query:

java DistributedSearch distributed systems

The implementation uses Java 17-compatible language and library features.

## 8. PostgreSQL implementation

File: distributed_search.sql

The database implementation uses PostgreSQL full-text search.

Its architecture includes:

### Document storage

The search_documents table stores document metadata, content, shard assignment, and a generated search vector.

### Inverted index

A GIN index is created over the search_vector column.

GIN indexes provide efficient lookup of lexemes in PostgreSQL full-text search.

### Document insertion

The add_search_document function:

- Validates document IDs.
- Checks input values.
- Rejects empty documents.
- Assigns documents to logical shards.
- Inserts documents into PostgreSQL.

### Query execution

The distributed_search function:

- Validates the query.
- Converts input text using plainto_tsquery.
- Uses the indexed search vector.
- Retrieves documents matching all query terms.
- Ranks results using ts_rank_cd.
- Returns a limited result set.

Execute:

psql -U postgres -d search_database -f distributed_search.sql

The SQL implementation uses PostgreSQL's native ranking function rather than reproducing the BM25 implementation. PostgreSQL's text-search configuration, stemming, stop-word handling, and ranking behavior differ from the application-language implementations.

The script creates logical shards in one PostgreSQL table. These are not physically distributed database nodes.

## 9. Elasticsearch architecture considerations

The project demonstrates fundamental search-engine concepts that also appear in Elasticsearch.

Elasticsearch uses Apache Lucene internally to provide inverted indexing and document retrieval.

Important architectural components include:

### Index

An Elasticsearch index represents a logical collection of searchable documents.

### Shards

An index is divided into primary shards.

Primary shards distribute data and search workloads across available nodes.

### Replicas

Replica shards provide additional search capacity and help maintain availability when nodes fail.

### Inverted indexes

Lucene maintains term dictionaries and posting lists that support efficient document retrieval.

### Coordinating nodes

A coordinating node distributes search requests to relevant shards, collects their responses, and combines the results.

### Distributed ranking

Search requests execute across multiple shards.

Distributed scoring may require collection-wide term statistics to improve score consistency.

Elasticsearch supports BM25 as its default similarity algorithm for standard text fields.

## 10. Complexity analysis

Let:

- N = Number of documents.
- T = Total number of indexed tokens.
- V = Number of distinct indexed terms.
- P(t) = Number of documents containing term t.
- Q = Number of distinct query terms.
- R = Number of matching documents.

### Document indexing

Tokenization and term-frequency calculation require approximately:

O(L)

Where L is the number of tokens in a document.

Inserting the document into the inverted index requires:

O(L) expected time with hash-based storage.

Total indexing complexity across all documents is:

O(T) expected time.

### Query retrieval

Collecting posting lists requires approximately:

O(sum(P(t)))

Across the query terms.

The implementation intersects candidate document sets using hash-based operations.

The straightforward intersection implementation has an expected cost dependent on the posting-list sizes and candidate-set sizes.

### Ranking

BM25 scoring requires:

O(R × Q)

### Sorting

Sorting the matching documents requires:

O(R log R)

The implementation can reduce ranking and sorting overhead by using a top-K selection algorithm when only a small number of results are required.

### Storage

The inverted index requires approximately:

O(T + N)

Storage for term occurrences and document metadata.

## 11. Validation and security

The implementations include:

- Positive shard-count validation.
- Unique document ID enforcement.
- Document-content validation.
- Query-type validation.
- Positive result-limit validation.
- Empty-query handling.
- Empty-result handling.
- Deterministic ranking tie-breaking.
- Input tokenization.
- Controlled exception handling.

The PostgreSQL implementation uses parameterized function arguments and native full-text query construction rather than dynamically executing SQL strings.

Production implementations should also include:

- Authentication and authorization.
- Request-size limits.
- Query timeouts.
- Rate limiting.
- Document-level access controls.
- Encryption in transit and at rest.
- Audit logging.
- Resource limits.
- Protection against expensive wildcard and regular-expression queries.

## 12. Performance and scalability considerations

The current implementation is an educational distributed-search simulation.

A production search architecture requires additional capabilities.

### Distributed execution

Each shard should execute independently, preferably on separate nodes.

### Parallel retrieval

Search requests should execute concurrently across relevant shards.

### Replica management

Replicas should provide redundancy and additional read capacity.

### Query caching

Frequently executed queries and filter results can be cached.

### Index optimization

Common optimizations include:

- Efficient posting-list compression.
- Skip lists and block-based posting structures.
- Segment merging.
- Bulk document ingestion.
- Index refresh management.
- Memory-aware caching.

### Result aggregation

The coordinator should merge shard-level results and apply consistent global ranking statistics.

### Failure handling

A production coordinator should handle:

- Unavailable shards.
- Network timeouts.
- Partial responses.
- Retry policies.
- Duplicate responses.
- Node failures.
- Replica promotion.

## 13. Testing scenarios

The following scenarios should be tested:

| Test | Expected behavior |
|---|---|
| Search for distributed search | Returns documents containing both terms |
| Search for inverted index | Returns documents containing both terms |
| Search for elasticsearch | Returns matching documents |
| Search for unknown term | Returns no results |
| Empty query | Returns an empty result in application implementations |
| Duplicate document ID | Rejects insertion |
| Negative document ID | Rejects insertion |
| Zero shard count | Rejects engine initialization |
| Zero result limit | Rejects search |
| Repeated query terms | Processes each distinct term once |
| Multiple matching documents | Sorts by relevance |
| Equal relevance scores | Sorts by document ID |

## 14. Future enhancements

Possible extensions include:

1. Implement actual Elasticsearch integration using its REST API.
2. Replace logical shards with independent network-accessible search nodes.
3. Introduce distributed parallel query execution.
4. Add BM25-based scoring to the PostgreSQL implementation.
5. Implement phrase queries and proximity search.
6. Support fuzzy matching and autocomplete.
7. Introduce field-specific indexing and ranking.
8. Add filters, facets, and aggregations.
9. Implement document updates and deletion.
10. Introduce replication and automatic shard recovery.
11. Add query caching and performance monitoring.
12. Benchmark indexing throughput and query latency.

## 15. Technical outcome

This project demonstrates how inverted indexes, distributed shards, query coordination, Boolean retrieval, and relevance ranking work together in a search architecture.

The four application-language implementations use the same tokenization rules, logical sharding strategy, Boolean AND retrieval, and BM25 scoring formula.

The PostgreSQL implementation demonstrates native database-backed inverted indexing through GIN and full-text search.

Together, these implementations provide a foundation for understanding the architecture behind scalable search systems such as Elasticsearch and Apache Lucene.
