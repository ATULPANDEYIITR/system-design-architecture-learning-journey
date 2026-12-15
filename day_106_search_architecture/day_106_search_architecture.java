// Java 17
// File: DistributedSearch.java

import java.util.*;
import java.util.regex.Pattern;

public class DistributedSearch {

    private static final double K1 = 1.5;
    private static final double B = 0.75;

    private static final Pattern TOKEN_PATTERN =
            Pattern.compile("[a-z0-9]+");

    static class Document {
        final int id;
        final String title;
        final String content;

        Document(int id, String title, String content) {
            this.id = id;
            this.title = Objects.requireNonNull(title);
            this.content = Objects.requireNonNull(content);

            if (id < 0) {
                throw new IllegalArgumentException(
                        "Negative document ID."
                );
            }
        }
    }

    static class SearchResult {
        final int id;
        final String title;
        final double score;
        final int shard;

        SearchResult(
                int id,
                String title,
                double score,
                int shard
        ) {
            this.id = id;
            this.title = title;
            this.score = score;
            this.shard = shard;
        }
    }

    static class Shard {
        final Map<Integer, Document> documents =
                new HashMap<>();

        final Map<String, Map<Integer, Integer>> index =
                new HashMap<>();
    }

    static class SearchEngine {
        private final int shardCount;
        private final List<Shard> shards = new ArrayList<>();

        private final Map<Integer, Document> documents =
                new HashMap<>();

        private final Map<Integer, Integer> lengths =
                new HashMap<>();

        private long totalLength = 0;

        SearchEngine(int shardCount) {
            if (shardCount < 1) {
                throw new IllegalArgumentException(
                        "Shard count must be positive."
                );
            }

            this.shardCount = shardCount;

            for (int i = 0; i < shardCount; i++) {
                shards.add(new Shard());
            }
        }

        private static List<String> tokenize(String text) {
            if (text == null) {
                throw new IllegalArgumentException(
                        "Text cannot be null."
                );
            }

            List<String> tokens = new ArrayList<>();

            var matcher = TOKEN_PATTERN.matcher(
                    text.toLowerCase(Locale.ROOT)
            );

            while (matcher.find()) {
                tokens.add(matcher.group());
            }

            return tokens;
        }

        void addDocument(Document document) {
            Objects.requireNonNull(document);

            if (documents.containsKey(document.id)) {
                throw new IllegalArgumentException(
                        "Duplicate document ID."
                );
            }

            List<String> tokens = tokenize(
                    document.title + " " + document.content
            );

            if (tokens.isEmpty()) {
                throw new IllegalArgumentException(
                        "Document cannot be empty."
                );
            }

            int shardId = document.id % shardCount;
            Shard shard = shards.get(shardId);

            Map<String, Integer> frequencies = new HashMap<>();

            for (String token : tokens) {
                frequencies.merge(token, 1, Integer::sum);
            }

            shard.documents.put(document.id, document);

            for (Map.Entry<String, Integer> entry :
                    frequencies.entrySet()) {

                shard.index
                        .computeIfAbsent(
                                entry.getKey(),
                                key -> new HashMap<>()
                        )
                        .put(document.id, entry.getValue());
            }

            documents.put(document.id, document);
            lengths.put(document.id, tokens.size());
            totalLength += tokens.size();
        }

        List<SearchResult> search(String query, int limit) {
            if (limit < 1) {
                throw new IllegalArgumentException(
                        "Limit must be positive."
                );
            }

            List<String> terms = new ArrayList<>(
                    new LinkedHashSet<>(tokenize(query))
            );

            if (terms.isEmpty() || documents.isEmpty()) {
                return Collections.emptyList();
            }

            double totalDocuments = documents.size();
            double averageLength = totalLength / totalDocuments;

            Map<String, Map<Integer, Integer>> globalPostings =
                    new HashMap<>();

            // Aggregate local posting lists from all shards.
            for (String term : terms) {
                Map<Integer, Integer> merged = new HashMap<>();

                for (Shard shard : shards) {
                    Map<Integer, Integer> local =
                            shard.index.get(term);

                    if (local != null) {
                        merged.putAll(local);
                    }
                }

                globalPostings.put(term, merged);
            }

            // Find documents containing every query term.
            Set<Integer> candidates = new HashSet<>(
                    globalPostings.get(terms.get(0)).keySet()
            );

            for (int i = 1; i < terms.size(); i++) {
                candidates.retainAll(
                        globalPostings.get(terms.get(i)).keySet()
                );
            }

            List<SearchResult> results = new ArrayList<>();

            for (int id : candidates) {
                int documentLength = lengths.get(id);
                double score = 0.0;

                for (String term : terms) {
                    Map<Integer, Integer> postings =
                            globalPostings.get(term);

                    int frequency = postings.get(id);
                    double df = postings.size();

                    double idf = Math.log(
                            1.0 +
                            (totalDocuments - df + 0.5) /
                                    (df + 0.5)
                    );

                    double denominator =
                            frequency +
                            K1 * (
                                    1.0 - B +
                                    B * documentLength / averageLength
                            );

                    score += idf *
                            frequency * (K1 + 1.0) / denominator;
                }

                Document document = documents.get(id);

                results.add(new SearchResult(
                        id,
                        document.title,
                        score,
                        id % shardCount
                ));
            }

            results.sort(
                    Comparator
                            .comparingDouble(
                                    (SearchResult result) -> result.score
                            )
                            .reversed()
                            .thenComparingInt(result -> result.id)
            );

            return new ArrayList<>(
                    results.subList(
                            0,
                            Math.min(limit, results.size())
                    )
            );
        }
    }

    public static void main(String[] args) {
        try {
            SearchEngine engine = new SearchEngine(3);

            List<Document> sampleDocuments = List.of(
                    new Document(
                            1,
                            "Distributed Search",
                            "Distributed search systems use multiple shards "
                                    + "to process large document collections."
                    ),
                    new Document(
                            2,
                            "Inverted Index",
                            "An inverted index maps terms to documents "
                                    + "and supports efficient information retrieval."
                    ),
                    new Document(
                            3,
                            "Elasticsearch Architecture",
                            "Elasticsearch distributes inverted indexes "
                                    + "across nodes using shards and replicas."
                    ),
                    new Document(
                            4,
                            "Search Optimization",
                            "Search engines use ranking algorithms "
                                    + "and indexing to improve retrieval performance."
                    ),
                    new Document(
                            5,
                            "Distributed Systems",
                            "Distributed systems provide scalability "
                                    + "and fault tolerance through multiple nodes."
                    )
            );

            for (Document document : sampleDocuments) {
                engine.addDocument(document);
            }

            String query = args.length > 0
                    ? String.join(" ", args)
                    : "distributed search";

            List<SearchResult> results = engine.search(query, 10);

            System.out.println("\nQuery: " + query);
            System.out.println(
                    "Documents indexed: " + sampleDocuments.size()
            );

            System.out.println("\nSearch Results:");

            if (results.isEmpty()) {
                System.out.println("No matching documents found.");
                return;
            }

            for (SearchResult result : results) {
                System.out.printf(
                        Locale.ROOT,
                        "ID=%d | Shard=%d | Score=%.6f | Title=%s%n",
                        result.id,
                        result.shard,
                        result.score,
                        result.title
                );
            }

        } catch (IllegalArgumentException |
                 NullPointerException error) {

            System.err.println(
                    "Search error: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}
