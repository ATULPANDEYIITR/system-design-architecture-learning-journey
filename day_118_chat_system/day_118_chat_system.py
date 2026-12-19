"""Day 118 - Chat System: per-room ordering and idempotent message submission."""
from dataclasses import dataclass, asdict

@dataclass(frozen=True)
class Message:
    room: str
    client_message_id: str
    sender: str
    sequence: int
    body: str

class ChatStore:
    def __init__(self):
        self.next_sequence = {}
        self.by_idempotency_key = {}
        self.messages = {}

    def send(self, room, sender, client_id, body):
        if not room or not sender or not client_id or not body:
            raise ValueError("room, sender, client ID and body are required")
        key = (room, sender, client_id)
        if key in self.by_idempotency_key:
            return self.by_idempotency_key[key]
        sequence = self.next_sequence.get(room, 0) + 1
        message = Message(room, client_id, sender, sequence, body)
        self.next_sequence[room] = sequence
        self.by_idempotency_key[key] = message
        self.messages.setdefault(room, []).append(message)
        return message

if __name__ == "__main__":
    store = ChatStore()
    first = store.send("room-7","user-A","client-msg-A","Hello")
    retry = store.send("room-7","user-A","client-msg-A","Hello")
    second = store.send("room-7","user-B","client-msg-B","Hi")
    print(asdict(first))
    print("redelivery returns original:", asdict(retry))
    print("next sequence:", second.sequence)
    print("Sequence is scoped to a conversation, not globally across all chats.")
