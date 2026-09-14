CREATE TABLE messages (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    sender_id     TEXT NOT NULL,
    sender_name   TEXT NOT NULL,
    recipient_id  TEXT,
    body          TEXT NOT NULL,
    created_at    TEXT NOT NULL,
    read_at       TEXT
);

CREATE INDEX idx_messages_clinic_created ON messages (clinic_id, created_at);
CREATE INDEX idx_messages_sender ON messages (sender_id);
CREATE INDEX idx_messages_recipient ON messages (recipient_id);
