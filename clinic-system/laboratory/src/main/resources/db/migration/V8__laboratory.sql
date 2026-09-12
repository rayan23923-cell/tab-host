CREATE TABLE lab_tests (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    name          TEXT NOT NULL,
    department    TEXT NOT NULL DEFAULT '',
    category      TEXT NOT NULL DEFAULT '',
    sample_type   TEXT NOT NULL DEFAULT '',
    unit          TEXT NOT NULL DEFAULT '',
    normal_range  TEXT NOT NULL DEFAULT '',
    price         REAL NOT NULL DEFAULT 0,
    input_type    TEXT NOT NULL DEFAULT 'text',
    -- normalRangeMale/Female, panicLow/High, reagentType, notes, formula, description,
    -- options, defaultValue, abnormalFindings: optional metadata, never queried individually.
    extra_json    TEXT NOT NULL DEFAULT '{}'
);

CREATE INDEX idx_lab_tests_clinic ON lab_tests (clinic_id);

CREATE TABLE lab_groups (
    id             TEXT PRIMARY KEY,
    clinic_id      TEXT NOT NULL,
    name           TEXT NOT NULL,
    type           TEXT NOT NULL DEFAULT 'group',
    price          REAL NOT NULL DEFAULT 0,
    description    TEXT NOT NULL DEFAULT '',
    test_ids_json  TEXT NOT NULL DEFAULT '[]'
);

CREATE INDEX idx_lab_groups_clinic ON lab_groups (clinic_id);

CREATE TABLE lab_requests (
    id                        TEXT PRIMARY KEY,
    clinic_id                 TEXT NOT NULL,
    patient_id                TEXT NOT NULL,
    patient_name              TEXT NOT NULL,
    test_ids_json             TEXT NOT NULL DEFAULT '[]',
    group_id                  TEXT,
    group_name                TEXT,
    type                      TEXT NOT NULL DEFAULT 'single',
    status                    TEXT NOT NULL DEFAULT 'pending',
    date                      TEXT NOT NULL,
    sent_to_accountant_date   TEXT,
    technician_notes          TEXT,
    sample_type               TEXT,
    results_json              TEXT NOT NULL DEFAULT '{}',
    total_price               REAL NOT NULL DEFAULT 0,
    base_price                REAL NOT NULL DEFAULT 0,
    discount                  REAL NOT NULL DEFAULT 0,
    requested_by_doctor_id    TEXT,
    requested_by_doctor_name  TEXT,
    sent_to_accountant        INTEGER NOT NULL DEFAULT 0,
    payment_status            TEXT NOT NULL DEFAULT 'unpaid',
    paid_amount                REAL NOT NULL DEFAULT 0,
    created_at                TEXT NOT NULL,
    updated_at                TEXT NOT NULL
);

CREATE INDEX idx_lab_requests_clinic ON lab_requests (clinic_id);
CREATE INDEX idx_lab_requests_clinic_status ON lab_requests (clinic_id, status);
CREATE INDEX idx_lab_requests_patient ON lab_requests (patient_id);
