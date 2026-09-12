CREATE TABLE notes (
    id          TEXT PRIMARY KEY,
    clinic_id   TEXT NOT NULL,
    title       TEXT NOT NULL,
    content     TEXT NOT NULL DEFAULT '',
    updated_at  TEXT NOT NULL
);

CREATE INDEX idx_notes_clinic ON notes (clinic_id);
CREATE INDEX idx_notes_clinic_updated ON notes (clinic_id, updated_at);

CREATE TABLE todo_items (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    title         TEXT NOT NULL,
    is_completed  INTEGER NOT NULL DEFAULT 0,
    created_at    TEXT NOT NULL
);

CREATE INDEX idx_todo_items_clinic ON todo_items (clinic_id);
