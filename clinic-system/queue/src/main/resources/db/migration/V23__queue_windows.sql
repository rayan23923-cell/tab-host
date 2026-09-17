CREATE TABLE queue_windows (
    id                 TEXT PRIMARY KEY,
    clinic_id          TEXT NOT NULL,
    name               TEXT NOT NULL,
    sort_order         INTEGER NOT NULL DEFAULT 0,
    status             TEXT NOT NULL DEFAULT 'waiting',
    status_note        TEXT,
    -- Denormalized ref to the queue_entries row currently being served here; nullable since a
    -- window can be empty (nothing enforced at the DB level, mirroring queue_entries below).
    current_entry_id   TEXT,
    created_at         TEXT NOT NULL,
    updated_at         TEXT NOT NULL
);

CREATE INDEX idx_queue_windows_clinic ON queue_windows (clinic_id);

-- NULL = unassigned pool (the queue's original, single-lane behavior).
ALTER TABLE queue_entries ADD COLUMN window_id TEXT NULL;
