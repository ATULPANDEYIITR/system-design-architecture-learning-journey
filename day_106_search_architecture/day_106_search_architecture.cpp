// C++17
// File: distributed_search.cpp

#include <algorithm>
#include <cmath>
#include <cctype>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

using namespace std;

struct Document {
    int id;
    string title;
    string content;
};

struct SearchResult {
    int id;
    string title;
    double score;
    int shard;
};

class SearchEngine {
private:
    using PostingList = unordered_map<int, int>;

    struct Shard {
        unordered_map<int, Document> documents;
        unordered_map<string, PostingList> index;
    };

    vector<Shard> shards;
    unordered_map<int, Document> documents;
    unordered_map<int, int> lengths;

    int shardCount;
    long long totalLength = 0;

    const double k1 = 1.5;
    const double b = 0.75;

    static vector<string> tokenize(const string& text) {
        vector<string> tokens;
        string token;

        for (unsigned char character : text) {
            if (isalnum(character)) {
                token += static_cast<char>(
                    tolower(character)
                );
            } else if (!token.empty()) {
                tokens.push_back(token);
                token.clear();
            }
        }

        if (!token.empty()) {
            tokens.push_back(token);
        }

        return tokens;
    }

public:
    explicit SearchEngine(int count) : shardCount(count) {
        if (count < 1) {
            throw invalid_argument(
                "Shard count must be positive."
            );
        }

        shards.resize(count);
    }

    void addDocument(const Document& document) {
        if (document.id < 0) {
            throw invalid_argument("Negative document ID.");
        }

        if (documents.count(document.id)) {
            throw invalid_argument("Duplicate document ID.");
        }

        vector<string> tokens = tokenize(
            document.title + " " + document.content
        );

        if (tokens.empty()) {
            throw invalid_argument("Empty document.");
        }

        int shardId = document.id % shardCount;
        Shard& shard = shards[shardId];

        unordered_map<string, int> frequencies;

        for (const string& token : tokens) {
            frequencies[token]++;
        }

        shard.documents.emplace(document.id, document);

        for (const auto& [term, frequency] : frequencies) {
            shard.index[term][document.id] = frequency;
        }

        documents.emplace(document.id, document);
        lengths[document.id] = static_cast<int>(tokens.size());
        totalLength += static_cast<long long>(tokens.size());
    }

    vector<SearchResult> search(
        const string& query,
        int limit = 10
    ) const {
        if (limit < 1) {
            throw invalid_argument("Limit must be positive.");
        }

        vector<string> parsed = tokenize(query);
        set<string> uniqueTerms(
            parsed.begin(), parsed.end()
        );

        vector<string> terms(
            uniqueTerms.begin(), uniqueTerms.end()
        );

        if (terms.empty() || documents.empty()) {
            return {};
        }

        const double totalDocuments =
            static_cast<double>(documents.size());

        const double averageLength =
            static_cast<double>(totalLength) / totalDocuments;

        unordered_map<string, PostingList> globalPostings;

        // Merge distributed posting lists.
        for (const string& term : terms) {
            PostingList merged;

            for (const Shard& shard : shards) {
                auto iterator = shard.index.find(term);

                if (iterator != shard.index.end()) {
                    for (const auto& posting : iterator->second) {
                        merged.emplace(posting.first, posting.second);
                    }
                }
            }

            globalPostings.emplace(term, move(merged));
        }

        // Boolean AND intersection.
        set<int> candidates;

        for (const auto& posting : globalPostings.at(terms[0])) {
            candidates.insert(posting.first);
        }

        for (size_t i = 1; i < terms.size(); ++i) {
            const auto& postings = globalPostings.at(terms[i]);

            for (auto iterator = candidates.begin();
                 iterator != candidates.end();) {
                if (!postings.count(*iterator)) {
                    iterator = candidates.erase(iterator);
                } else {
                    ++iterator;
                }
            }
        }

        vector<SearchResult> results;

        for (int id : candidates) {
            double score = 0.0;
            int documentLength = lengths.at(id);

            for (const string& term : terms) {
                const auto& postings = globalPostings.at(term);

                int frequency = postings.at(id);
                double df = static_cast<double>(postings.size());

                double idf = log(
                    1.0 +
                    (totalDocuments - df + 0.5) / (df + 0.5)
                );

                double denominator =
                    frequency +
                    k1 * (
                        1.0 - b +
                        b * documentLength / averageLength
                    );

                score += idf *
                    frequency * (k1 + 1.0) / denominator;
            }

            results.push_back({
                id,
                documents.at(id).title,
                score,
                id % shardCount
            });
        }

        sort(
            results.begin(),
            results.end(),
            [](const SearchResult& a, const SearchResult& b) {
                if (a.score != b.score) {
                    return a.score > b.score;
                }

                return a.id < b.id;
            }
        );

        if (results.size() > static_cast<size_t>(limit)) {
            results.resize(limit);
        }

        return results;
    }
};

int main(int argc, char* argv[]) {
    try {
        SearchEngine engine(3);

        vector<Document> sampleDocuments = {
            {
                1,
                "Distributed Search",
                "Distributed search systems use multiple shards "
                "to process large document collections."
            },
            {
                2,
                "Inverted Index",
                "An inverted index maps terms to documents "
                "and supports efficient information retrieval."
            },
            {
                3,
                "Elasticsearch Architecture",
                "Elasticsearch distributes inverted indexes "
                "across nodes using shards and replicas."
            },
            {
                4,
                "Search Optimization",
                "Search engines use ranking algorithms "
                "and indexing to improve retrieval performance."
            },
            {
                5,
                "Distributed Systems",
                "Distributed systems provide scalability "
                "and fault tolerance through multiple nodes."
            }
        };

        for (const auto& document : sampleDocuments) {
            engine.addDocument(document);
        }

        string query = "distributed search";

        if (argc > 1) {
            query.clear();

            for (int i = 1; i < argc; ++i) {
                if (!query.empty()) {
                    query += " ";
                }

                query += argv[i];
            }
        }

        vector<SearchResult> results = engine.search(query, 10);

        cout << "\nQuery: " << query << '\n';
        cout << "Documents indexed: "
             << sampleDocuments.size() << '\n';

        cout << "\nSearch Results:\n";

        if (results.empty()) {
            cout << "No matching documents found.\n";
            return 0;
        }

        for (const auto& result : results) {
            cout << fixed << setprecision(6)
                 << "ID=" << result.id
                 << " | Shard=" << result.shard
                 << " | Score=" << result.score
                 << " | Title=" << result.title
                 << '\n';
        }

    } catch (const exception& error) {
        cerr << "Search error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
