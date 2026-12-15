// JavaScript (Node.js)
// File: distributed_search.js

"use strict";

const K1 = 1.5;
const B = 0.75;

class SearchEngine {
    constructor(shardCount = 3) {
        if (!Number.isInteger(shardCount) || shardCount < 1) {
            throw new Error("Shard count must be positive.");
        }

        this.shardCount = shardCount;
        this.documents = new Map();
        this.lengths = new Map();
        this.totalLength = 0;

        this.shards = Array.from(
            { length: shardCount },
            () => ({
                documents: new Map(),
                index: new Map()
            })
        );
    }

    static tokenize(text) {
        if (typeof text !== "string") {
            throw new TypeError("Text must be a string.");
        }

        return text.toLowerCase().match(/[a-z0-9]+/g) || [];
    }

    addDocument(document) {
        if (
            !document ||
            !Number.isSafeInteger(document.id) ||
            document.id < 0 ||
            typeof document.title !== "string" ||
            typeof document.content !== "string"
        ) {
            throw new Error("Invalid document.");
        }

        if (this.documents.has(document.id)) {
            throw new Error("Duplicate document ID.");
        }

        const tokens = SearchEngine.tokenize(
            document.title + " " + document.content
        );

        if (tokens.length === 0) {
            throw new Error("Document cannot be empty.");
        }

        const shardId = document.id % this.shardCount;
        const shard = this.shards[shardId];

        const frequencies = new Map();

        for (const token of tokens) {
            frequencies.set(
                token,
                (frequencies.get(token) || 0) + 1
            );
        }

        const storedDocument = Object.freeze({
            id: document.id,
            title: document.title,
            content: document.content
        });

        shard.documents.set(document.id, storedDocument);

        for (const [term, frequency] of frequencies) {
            if (!shard.index.has(term)) {
                shard.index.set(term, new Map());
            }

            shard.index.get(term).set(document.id, frequency);
        }

        this.documents.set(document.id, storedDocument);
        this.lengths.set(document.id, tokens.length);
        this.totalLength += tokens.length;
    }

    search(query, limit = 10) {
        if (!Number.isInteger(limit) || limit < 1) {
            throw new Error("Limit must be positive.");
        }

        const terms = [
            ...new Set(SearchEngine.tokenize(query))
        ];

        if (terms.length === 0 || this.documents.size === 0) {
            return [];
        }

        const totalDocuments = this.documents.size;
        const averageLength = this.totalLength / totalDocuments;

        const globalPostings = new Map();
        const documentFrequency = new Map();

        // Aggregate postings and statistics from all shards.
        for (const term of terms) {
            const postings = new Map();

            for (const shard of this.shards) {
                const localPostings = shard.index.get(term);

                if (!localPostings) {
                    continue;
                }

                for (const [id, frequency] of localPostings) {
                    postings.set(id, frequency);
                }
            }

            globalPostings.set(term, postings);
            documentFrequency.set(term, postings.size);
        }

        // Boolean AND across query terms.
        let candidates = new Set(
            globalPostings.get(terms[0]).keys()
        );

        for (const term of terms.slice(1)) {
            const postings = globalPostings.get(term);

            candidates = new Set(
                [...candidates].filter(id => postings.has(id))
            );
        }

        const results = [];

        for (const id of candidates) {
            const document = this.documents.get(id);
            const documentLength = this.lengths.get(id);

            let score = 0;

            for (const term of terms) {
                const frequency = globalPostings.get(term).get(id);
                const df = documentFrequency.get(term);

                const idf = Math.log(
                    1 + (totalDocuments - df + 0.5) / (df + 0.5)
                );

                const denominator =
                    frequency +
                    K1 * (
                        1 - B +
                        B * documentLength / averageLength
                    );

                score += idf *
                    frequency * (K1 + 1) / denominator;
            }

            results.push({
                id,
                title: document.title,
                score: Number(score.toFixed(6)),
                shard: id % this.shardCount
            });
        }

        results.sort(
            (a, b) => b.score - a.score || a.id - b.id
        );

        return results.slice(0, limit);
    }
}

function main() {
    const engine = new SearchEngine(3);

    const documents = [
        {
            id: 1,
            title: "Distributed Search",
            content: "Distributed search systems use multiple shards to process large document collections."
        },
        {
            id: 2,
            title: "Inverted Index",
            content: "An inverted index maps terms to documents and supports efficient information retrieval."
        },
        {
            id: 3,
            title: "Elasticsearch Architecture",
            content: "Elasticsearch distributes inverted indexes across nodes using shards and replicas."
        },
        {
            id: 4,
            title: "Search Optimization",
            content: "Search engines use ranking algorithms and indexing to improve retrieval performance."
        },
        {
            id: 5,
            title: "Distributed Systems",
            content: "Distributed systems provide scalability and fault tolerance through multiple nodes."
        }
    ];

    try {
        for (const document of documents) {
            engine.addDocument(document);
        }

        const query = process.argv.slice(2).join(" ") ||
            "distributed search";

        const results = engine.search(query, 10);

        console.log(`\nQuery: ${query}`);
        console.log(`Documents indexed: ${engine.documents.size}`);
        console.log("\nSearch Results:");

        if (results.length === 0) {
            console.log("No matching documents found.");
            return;
        }

        for (const result of results) {
            console.log(
                `ID=${result.id} | ` +
                `Shard=${result.shard} | ` +
                `Score=${result.score} | ` +
                `Title=${result.title}`
            );
        }
    } catch (error) {
        console.error("Search error:", error.message);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = SearchEngine;
