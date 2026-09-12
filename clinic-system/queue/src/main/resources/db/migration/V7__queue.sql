CREATE TABLE queue_entries (
    id               TEXT PRIMARY KEY,
    clinic_id        TEXT NOT NULL,
    patient_name     TEXT NOT NULL,
    service_type     TEXT NOT NULL DEFAULT '',
    timestamp        TEXT NOT NULL,
    sequence_number  INTEGER NOT NULL,
    is_called        INTEGER NOT NULL DEFAULT 0,
    -- Base64 TTS announcement audio the client generated; opaque to the server.
    base64_audio     TEXT,
    created_at       TEXT NOT NULL,
    updated_at       TEXT NOT NULL
);

CREATE INDEX idx_queue_entries_clinic ON queue_entries (clinic_id);
CREATE INDEX idx_queue_entries_clinic_seq ON queue_entries (clinic_id, sequence_number);
