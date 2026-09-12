CREATE TABLE prescriptions (
    id                       TEXT PRIMARY KEY,
    clinic_id                TEXT NOT NULL,
    patient_id               TEXT,
    patient_name             TEXT NOT NULL,
    age                      TEXT NOT NULL DEFAULT '',
    sex                      TEXT NOT NULL DEFAULT '',
    notes                    TEXT NOT NULL DEFAULT '',
    prefix                   TEXT NOT NULL DEFAULT '',
    suffix                   TEXT NOT NULL DEFAULT '',
    requested_by_doctor_id   TEXT,
    requested_by_doctor_name TEXT,
    status                   TEXT NOT NULL DEFAULT 'pending',
    date                     TEXT NOT NULL,
    -- List of the client's `Drug` objects, exactly as it already assembles them locally.
    drugs_json               TEXT NOT NULL DEFAULT '[]',
    created_by_id            TEXT,
    created_at               TEXT NOT NULL,
    updated_at               TEXT NOT NULL
);

CREATE INDEX idx_prescriptions_clinic ON prescriptions (clinic_id);
CREATE INDEX idx_prescriptions_clinic_date ON prescriptions (clinic_id, date);
CREATE INDEX idx_prescriptions_patient ON prescriptions (patient_id);
