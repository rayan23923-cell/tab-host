CREATE TABLE patients (
    id            TEXT PRIMARY KEY,
    full_name     TEXT NOT NULL,
    date_of_birth TEXT NOT NULL,
    gender        TEXT NOT NULL,
    national_id   TEXT NOT NULL DEFAULT '',
    is_active     INTEGER NOT NULL DEFAULT 1,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);

-- One row per patient, kept separate from the demographic core above so a basic patient
-- lookup never has to touch contact details.
CREATE TABLE patient_contacts (
    patient_id              TEXT PRIMARY KEY REFERENCES patients(id),
    phone                   TEXT NOT NULL DEFAULT '',
    email                   TEXT NOT NULL DEFAULT '',
    address                 TEXT NOT NULL DEFAULT '',
    emergency_contact_name  TEXT NOT NULL DEFAULT '',
    emergency_contact_phone TEXT NOT NULL DEFAULT ''
);

-- Sensitive clinical data: its own tables, never joined into a plain patient list query.
CREATE TABLE patient_medical_history (
    id           TEXT PRIMARY KEY,
    patient_id   TEXT NOT NULL REFERENCES patients(id),
    diagnosis    TEXT NOT NULL,
    diagnosed_at TEXT NULL,
    notes        TEXT NOT NULL DEFAULT '',
    recorded_at  TEXT NOT NULL
);
CREATE INDEX idx_medical_history_patient ON patient_medical_history (patient_id);

CREATE TABLE patient_allergies (
    id          TEXT PRIMARY KEY,
    patient_id  TEXT NOT NULL REFERENCES patients(id),
    allergen    TEXT NOT NULL,
    severity    TEXT NOT NULL,
    reaction    TEXT NOT NULL DEFAULT '',
    recorded_at TEXT NOT NULL
);
CREATE INDEX idx_allergies_patient ON patient_allergies (patient_id);

-- File bytes live on disk (see DocumentStorage); only metadata is in the database.
CREATE TABLE patient_documents (
    id                  TEXT PRIMARY KEY,
    patient_id          TEXT NOT NULL REFERENCES patients(id),
    file_name           TEXT NOT NULL,
    mime_type           TEXT NOT NULL,
    size_bytes          INTEGER NOT NULL,
    storage_path        TEXT NOT NULL,
    uploaded_by_user_id TEXT NOT NULL,
    uploaded_at         TEXT NOT NULL
);
CREATE INDEX idx_documents_patient ON patient_documents (patient_id);

CREATE TABLE health_safety_checks (
    id                  TEXT PRIMARY KEY,
    patient_id          TEXT NOT NULL REFERENCES patients(id),
    check_date          TEXT NOT NULL,
    result              TEXT NOT NULL,
    checked_by_user_id  TEXT NOT NULL,
    notes               TEXT NOT NULL DEFAULT '',
    medical_flags       TEXT NOT NULL DEFAULT '',
    created_at          TEXT NOT NULL
);
CREATE INDEX idx_health_safety_patient ON health_safety_checks (patient_id);

-- The existing patients.* permissions (seeded in V2) already cover create/read/update/delete
-- of the patient record itself; a health safety check is its own distinct clinical workflow
-- and gets its own permission rather than overloading patients.update for it.
INSERT INTO permissions (id, code, description) VALUES
    ('perm-health-safety-perform', 'health_safety.perform', 'Perform a health safety check before treatment');

INSERT INTO role_permissions (role_id, permission_id) VALUES
    ('role-admin', 'perm-health-safety-perform');
