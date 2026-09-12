-- Catalog of uploaded patient photos/radiographs. The bytes themselves live on disk under
-- AppConfig.uploadsPath (see PatientFileStorage) — storage_path is the path relative to that
-- root, never queried, only ever read back verbatim to locate the file.
CREATE TABLE patient_files (
    id                  TEXT PRIMARY KEY,
    clinic_id           TEXT NOT NULL,
    patient_id          TEXT NOT NULL,
    kind                TEXT NOT NULL,
    original_file_name  TEXT NOT NULL,
    content_type        TEXT NOT NULL,
    size_bytes          INTEGER NOT NULL,
    storage_path        TEXT NOT NULL,
    created_at          TEXT NOT NULL
);

CREATE INDEX idx_patient_files_clinic ON patient_files (clinic_id);
CREATE INDEX idx_patient_files_patient ON patient_files (patient_id);
