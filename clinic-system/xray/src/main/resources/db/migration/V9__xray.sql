CREATE TABLE xray_types (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    name          TEXT NOT NULL,
    category      TEXT NOT NULL DEFAULT '',
    modality      TEXT NOT NULL DEFAULT '',
    base_price    REAL NOT NULL DEFAULT 0,
    report_price  REAL NOT NULL DEFAULT 0,
    -- views, tags, inputRequired: small config lists/maps, never queried individually.
    extra_json    TEXT NOT NULL DEFAULT '{}'
);

CREATE INDEX idx_xray_types_clinic ON xray_types (clinic_id);

CREATE TABLE xray_requests (
    id                        TEXT PRIMARY KEY,
    clinic_id                 TEXT NOT NULL,
    patient_id                TEXT NOT NULL,
    patient_name              TEXT NOT NULL,
    xray_type_id              TEXT NOT NULL,
    xray_type_name            TEXT NOT NULL,
    category                  TEXT NOT NULL DEFAULT '',
    modality                  TEXT NOT NULL DEFAULT '',
    side                      TEXT,
    teeth_json                TEXT,
    arch                      TEXT,
    notes                     TEXT NOT NULL DEFAULT '',
    status                    TEXT NOT NULL DEFAULT 'pending',
    date                      TEXT NOT NULL,
    sent_to_accountant_date   TEXT,
    result_file_paths_json    TEXT,
    technician_notes          TEXT,
    with_report               INTEGER NOT NULL DEFAULT 0,
    total_price               REAL NOT NULL DEFAULT 0,
    base_price                REAL NOT NULL DEFAULT 0,
    discount                  REAL NOT NULL DEFAULT 0,
    requested_by_doctor_id    TEXT,
    requested_by_doctor_name  TEXT,
    is_manual_send            INTEGER NOT NULL DEFAULT 0,
    sent_to_accountant        INTEGER NOT NULL DEFAULT 0,
    payment_status            TEXT NOT NULL DEFAULT 'unpaid',
    paid_amount               REAL NOT NULL DEFAULT 0,
    manual_send_notes         TEXT,
    created_at                TEXT NOT NULL,
    updated_at                TEXT NOT NULL
);

CREATE INDEX idx_xray_requests_clinic ON xray_requests (clinic_id);
CREATE INDEX idx_xray_requests_clinic_status ON xray_requests (clinic_id, status);
CREATE INDEX idx_xray_requests_patient ON xray_requests (patient_id);
