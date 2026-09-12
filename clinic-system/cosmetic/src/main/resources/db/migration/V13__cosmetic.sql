CREATE TABLE cosmetic_sessions (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    patient_id    TEXT NOT NULL,
    patient_name  TEXT NOT NULL,
    date          TEXT NOT NULL,
    price_iqd     REAL NOT NULL DEFAULT 0,
    price_usd     REAL NOT NULL DEFAULT 0,
    paid_iqd      REAL NOT NULL DEFAULT 0,
    paid_usd      REAL NOT NULL DEFAULT 0,
    doctor_id     TEXT NOT NULL,
    notes         TEXT,
    type          TEXT NOT NULL,
    -- Everything specific to the session's type (laser machine/fluence/wavelength, botox
    -- brand/areas, filler volume/batch, skin-care treatmentType/cocktail), plus the visits
    -- list and before/after image paths — never queried individually on the server.
    details_json  TEXT NOT NULL DEFAULT '{}',
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);

CREATE INDEX idx_cosmetic_sessions_clinic ON cosmetic_sessions (clinic_id);
CREATE INDEX idx_cosmetic_sessions_patient ON cosmetic_sessions (patient_id);
CREATE INDEX idx_cosmetic_sessions_clinic_doctor ON cosmetic_sessions (clinic_id, doctor_id);

CREATE TABLE cosmetic_packages (
    id               TEXT PRIMARY KEY,
    clinic_id        TEXT NOT NULL,
    patient_id       TEXT NOT NULL,
    name             TEXT NOT NULL,
    type             TEXT NOT NULL,
    total_sessions   INTEGER NOT NULL,
    used_sessions    INTEGER NOT NULL DEFAULT 0,
    total_price_iqd  REAL NOT NULL DEFAULT 0,
    total_price_usd  REAL NOT NULL DEFAULT 0,
    purchase_date    TEXT NOT NULL
);

CREATE INDEX idx_cosmetic_packages_clinic ON cosmetic_packages (clinic_id);
CREATE INDEX idx_cosmetic_packages_patient ON cosmetic_packages (patient_id);

CREATE TABLE cosmetic_catalog_services (
    id                 TEXT PRIMARY KEY,
    clinic_id          TEXT NOT NULL,
    name               TEXT NOT NULL,
    type               TEXT NOT NULL,
    price              REAL NOT NULL DEFAULT 0,
    cost               REAL NOT NULL DEFAULT 0,
    doctor_percentage  REAL NOT NULL DEFAULT 0
);

CREATE INDEX idx_cosmetic_catalog_services_clinic ON cosmetic_catalog_services (clinic_id);

-- One row per clinic: exchange rate, laser machine settings, botox/filler brand lists,
-- skin-care treatment/serum lists — configuration the server never interprets.
CREATE TABLE cosmetic_settings (
    clinic_id      TEXT PRIMARY KEY,
    exchange_rate  REAL NOT NULL DEFAULT 1500,
    details_json   TEXT NOT NULL DEFAULT '{}'
);
