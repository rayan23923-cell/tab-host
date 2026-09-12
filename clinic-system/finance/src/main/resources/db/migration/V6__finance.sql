CREATE TABLE cost_entries (
    id              TEXT PRIMARY KEY,
    clinic_id       TEXT NOT NULL,
    patient_id      TEXT NOT NULL,
    service_name    TEXT NOT NULL,
    total_amount    REAL NOT NULL DEFAULT 0,
    paid_amount     REAL NOT NULL DEFAULT 0,
    date            TEXT NOT NULL,
    department      TEXT,
    doctor_id       TEXT,
    technician_id   TEXT,
    is_device       INTEGER NOT NULL DEFAULT 0,
    is_material     INTEGER NOT NULL DEFAULT 0,
    created_at      TEXT NOT NULL,
    updated_at      TEXT NOT NULL
);

CREATE INDEX idx_cost_entries_clinic ON cost_entries (clinic_id);
CREATE INDEX idx_cost_entries_patient ON cost_entries (patient_id);

CREATE TABLE expense_entries (
    id                     TEXT PRIMARY KEY,
    clinic_id              TEXT NOT NULL,
    description            TEXT NOT NULL,
    amount                 REAL NOT NULL DEFAULT 0,
    date                   TEXT NOT NULL,
    category               TEXT NOT NULL,
    payment_method         TEXT NOT NULL DEFAULT 'cash',
    notes                  TEXT NOT NULL DEFAULT '',
    attachment_paths_json  TEXT NOT NULL DEFAULT '[]',
    department             TEXT,
    staff_id               TEXT,
    created_at             TEXT NOT NULL,
    updated_at             TEXT NOT NULL
);

CREATE INDEX idx_expense_entries_clinic ON expense_entries (clinic_id);
