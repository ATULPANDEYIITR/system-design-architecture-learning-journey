CREATE TABLE IF NOT EXISTS conversations(
 conversation_id TEXT PRIMARY KEY,conversation_type TEXT NOT NULL CHECK(conversation_type IN('DIRECT','GROUP')),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW());
CREATE TABLE IF NOT EXISTS conversation_members(
 conversation_id TEXT REFERENCES conversations(conversation_id),user_id TEXT NOT NULL,
 joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),PRIMARY KEY(conversation_id,user_id));
CREATE TABLE IF NOT EXISTS chat_messages(
 message_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 conversation_id TEXT NOT NULL REFERENCES conversations(conversation_id),
 sequence_no BIGINT NOT NULL,sender_id TEXT NOT NULL,client_message_id TEXT NOT NULL,
 body TEXT NOT NULL,created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 UNIQUE(conversation_id,sequence_no),UNIQUE(conversation_id,sender_id,client_message_id));
CREATE TABLE IF NOT EXISTS message_receipts(
 message_id BIGINT REFERENCES chat_messages(message_id),user_id TEXT NOT NULL,
 delivered_at TIMESTAMPTZ,read_at TIMESTAMPTZ,PRIMARY KEY(message_id,user_id));
-- Retry-safe insertion: unique client_message_id prevents duplicate message records.
INSERT INTO conversations(conversation_id,conversation_type) VALUES('room-7','GROUP') ON CONFLICT DO NOTHING;
INSERT INTO chat_messages(conversation_id,sequence_no,sender_id,client_message_id,body)
VALUES('room-7',1,'user-A','client-msg-A','Hello') ON CONFLICT(conversation_id,sender_id,client_message_id) DO NOTHING;
SELECT sequence_no,sender_id,body,created_at FROM chat_messages
WHERE conversation_id='room-7' ORDER BY sequence_no;
