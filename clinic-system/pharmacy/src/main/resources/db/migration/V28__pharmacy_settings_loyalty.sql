-- Pharmacy-wide settings shared by every device (e.g. the dollar exchange rate and the loyalty
-- rules), and customers' loyalty points: earned on sales, spent as a discount.

CREATE TABLE pharmacy_settings (
    clinic_id  TEXT NOT NULL,
    key        TEXT NOT NULL,
    value      TEXT NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (clinic_id, key)
);

CREATE TABLE pharmacy_loyalty_entries (
    id           TEXT PRIMARY KEY,
    clinic_id    TEXT NOT NULL,
    customer_id  TEXT NOT NULL,
    points       INTEGER NOT NULL,
    reference_id TEXT,
    note         TEXT,
    created_at   TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_loyalty_customer ON pharmacy_loyalty_entries (clinic_id, customer_id);
