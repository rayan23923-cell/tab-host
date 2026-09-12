CREATE TABLE medical_conditions (
    id          TEXT PRIMARY KEY,
    clinic_id   TEXT NOT NULL,
    name        TEXT NOT NULL,
    category    TEXT NOT NULL DEFAULT 'General',
    image_path  TEXT,
    is_locked   INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX idx_medical_conditions_clinic ON medical_conditions (clinic_id);

CREATE TABLE oral_conditions (
    id          TEXT PRIMARY KEY,
    clinic_id   TEXT NOT NULL,
    name        TEXT NOT NULL,
    category    TEXT NOT NULL DEFAULT 'General',
    image_path  TEXT,
    is_locked   INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX idx_oral_conditions_clinic ON oral_conditions (clinic_id);
