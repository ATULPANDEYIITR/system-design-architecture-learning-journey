# Python 3
# File: distributed_search.py

from collections import defaultdict, Counter
from dataclasses import dataclass
import math
import re
import sys


@dataclass(frozen=True)
class Document:
    doc_id: int
    title: str
    content: str


class SearchEngine:
    def __init__(self, shard_count=3, k1=1.5, b=0.75):
        if not isinstance(shard_count, int) or shard_count < 1:
            raise ValueError("Shard count must be a positive integer.")

        if k1 <= 0 or not 0 <= b <= 1:
            raise ValueError("Invalid BM25 parameters.")

        self.shard_count = shard_count
        self.k1 = k1
        self.b = b
        self.shards = [
            {"documents": {}, "index": defaultdict(dict)}
            for _ in range(shard_count)
        ]
        self.documents = {}
        self.document_lengths = {}
        self.total_length = 0

    @staticmethod
    def tokenize(text):
        if not isinstance(text, str):
            raise TypeError("Text must be a string.")

        return re.findall(r"[a-z0-9]+", text.lower())

    def add_document(self, document):
        if not isinstance(document, Document):
            raise TypeError("Expected a Document instance.")

        if document.doc_id < 0:
            raise ValueError("Document ID cannot be negative.")

        if document.doc_id in self.documents:
            raise ValueError("Duplicate document ID.")

        tokens = self.tokenize(document.title + " " + document.content)

        if not tokens:
            raise ValueError("Document cannot be empty.")

        shard_id = document.doc_id % self.shard_count
        shard = self.shards[shard_id]

        frequencies = Counter(tokens)

        shard["documents"][document.doc_id] = document

        for term, frequency in frequencies.items():
            shard["index"][term][document.doc_id] = frequency

        self.documents[document.doc_id] = document
        self.document_lengths[document.doc_id] = len(tokens)
        self.total_length += len(tokens)

    def search(self, query, limit=10):
        if not isinstance(query, str):
            raise TypeError("Query must be a string.")

        if not isinstance(limit, int) or limit < 1:
            raise ValueError("Limit must be a positive integer.")

        terms = list(dict.fromkeys(self.tokenize(query)))

        if not terms or not self.documents:
            return []

        total_documents = len(self.documents)
        average_length = self.total_length / total_documents

        # Distributed term statistics and posting collection.
        document_frequency = defaultdict(int)
        distributed_postings = defaultdict(dict)

        for shard in self.shards:
            for term in terms:
                postings = shard["index"].get(term, {})

                document_frequency[term] += len(postings)
                distributed_postings[term].update(postings)

        # Boolean AND: retain documents containing every query term.
        matching_ids = set(distributed_postings[terms[0]])

        for term in terms[1:]:
            matching_ids.intersection_update(
                distributed_postings[term]
            )

        results = []

        for doc_id in matching_ids:
            document = self.documents[doc_id]
            doc_length = self.document_lengths[doc_id]
            score = 0.0

            for term in terms:
                frequency = distributed_postings[term][doc_id]
                df = document_frequency[term]

                idf = math.log(
                    1 + (total_documents - df + 0.5) / (df + 0.5)
                )

                denominator = frequency + self.k1 * (
                    1 - self.b
                    + self.b * doc_length / average_length
                )

                score += idf * (
                    frequency * (self.k1 + 1)
                ) / denominator

            results.append({
                "id": doc_id,
                "title": document.title,
                "score": round(score, 6),
                "shard": doc_id % self.shard_count
            })

        results.sort(key=lambda item: (-item["score"], item["id"]))

        return results[:limit]


def main():
    engine = SearchEngine(shard_count=3)

    documents = [
        Document(
            1, "Distributed Search",
            "Distributed search systems use multiple shards "
            "to process large document collections."
        ),
        Document(
            2, "Inverted Index",
            "An inverted index maps terms to documents "
            "and supports efficient information retrieval."
        ),
        Document(
            3, "Elasticsearch Architecture",
            "Elasticsearch distributes inverted indexes "
            "across nodes using shards and replicas."
        ),
        Document(
            4, "Search Optimization",
            "Search engines use ranking algorithms "
            "and indexing to improve retrieval performance."
        ),
        Document(
            5, "Distributed Systems",
            "Distributed systems provide scalability "
            "and fault tolerance through multiple nodes."
        ),
    ]

    for document in documents:
        engine.add_document(document)

    query = " ".join(sys.argv[1:]) if len(sys.argv) > 1 else "distributed search"

    try:
        results = engine.search(query, limit=10)

        print(f"\nQuery: {query}")
        print(f"Documents indexed: {len(engine.documents)}")
        print("\nSearch Results:")

        if not results:
            print("No matching documents found.")
            return

        for result in results:
            print(
                f"ID={result['id']} | "
                f"Shard={result['shard']} | "
                f"Score={result['score']} | "
                f"Title={result['title']}"
            )

    except (ValueError, TypeError) as error:
        print(f"Search error: {error}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
