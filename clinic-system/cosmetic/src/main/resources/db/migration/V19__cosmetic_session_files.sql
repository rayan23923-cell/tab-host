-- Catalog of uploaded before/after cosmetic session photos. The bytes themselves live on disk
-- under AppConfig.uploadsPath (see CosmeticSessionFileStorage) — storage_path is the path
-- relative to that root, never queried, only ever read back verbatim to locate the file.
-- Mirrors patients.patient_files exactly; see CosmeticSessionFile's KDoc for why files are keyed
-- by session_id even when the client attaches them to a nested visit.
CREATE TABLE cosmetic_session_files (
    id                  TEXT PRIMARY KEY,
    clinic_id           TEXT NOT NULL,
    session_id          TEXT NOT NULL,
    kind                TEXT NOT NULL,
    original_file_name  TEXT NOT NULL,
    content_type        TEXT NOT NULL,
    size_bytes          INTEGER NOT NULL,
    storage_path        TEXT NOT NULL,
    created_at          TEXT NOT NULL
);

CREATE INDEX idx_cosmetic_session_files_clinic ON cosmetic_session_files (clinic_id);
CREATE INDEX idx_cosmetic_session_files_session ON cosmetic_session_files (session_id);
