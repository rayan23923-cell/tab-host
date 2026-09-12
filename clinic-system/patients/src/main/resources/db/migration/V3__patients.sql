CREATE TABLE patients (
    id                     TEXT PRIMARY KEY,
    clinic_id              TEXT NOT NULL,
    name                   TEXT NOT NULL,
    age                    TEXT NOT NULL DEFAULT '',
    sex                    TEXT NOT NULL DEFAULT '',
    phone                  TEXT NOT NULL DEFAULT '',
    address                TEXT NOT NULL DEFAULT '',
    email                  TEXT NOT NULL DEFAULT '',
    medical_history        TEXT NOT NULL DEFAULT '',
    allergies              TEXT NOT NULL DEFAULT '',
    current_medications    TEXT NOT NULL DEFAULT '',
    chief_complaint        TEXT NOT NULL DEFAULT '',
    diagnosis              TEXT NOT NULL DEFAULT '',
    additional_exam_notes  TEXT NOT NULL DEFAULT '',
    marital_status         TEXT NOT NULL DEFAULT 'Single',
    is_pregnant            INTEGER NOT NULL DEFAULT 0,
    occupation             TEXT NOT NULL DEFAULT '',
    referral_doctor        TEXT NOT NULL DEFAULT '',
    drug_sensitivity       TEXT NOT NULL DEFAULT '',
    appointment_doctor     TEXT NOT NULL DEFAULT '',
    appointment_doctor_id  TEXT,
    appointment_status     TEXT NOT NULL DEFAULT 'pending',
    appointment_notes      TEXT NOT NULL DEFAULT '',
    appointment_room       TEXT,
    is_archived            INTEGER NOT NULL DEFAULT 0,
    created_by_id          TEXT,
    next_visit             TEXT,
    next_visit_end         TEXT,
    -- Dental chart, tooth surfaces, radiograph tags, anamnesis, treatment plans, ratings,
    -- follow-ups, image/drive references: deeply nested clinical detail with no relational
    -- access pattern, stored exactly as the client itself already stores it locally.
    clinical_data_json     TEXT NOT NULL DEFAULT '{}',
    created_at             TEXT NOT NULL,
    updated_at             TEXT NOT NULL
);

CREATE INDEX idx_patients_clinic ON patients (clinic_id);
CREATE INDEX idx_patients_clinic_archived ON patients (clinic_id, is_archived);
