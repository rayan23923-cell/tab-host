CREATE TABLE pharmacy_drugs (
    id                    TEXT PRIMARY KEY,
    clinic_id             TEXT NOT NULL,
    name                  TEXT NOT NULL,
    category              TEXT NOT NULL DEFAULT 'Other',
    form_category         TEXT NOT NULL DEFAULT 'Other',
    batch_number          TEXT,
    expiration_date       TEXT,
    quantity              INTEGER NOT NULL DEFAULT 0,
    purchase_price        REAL NOT NULL DEFAULT 0,
    selling_price         REAL NOT NULL DEFAULT 0,
    barcode               TEXT,
    manufacturer          TEXT,
    box                   TEXT,
    box_position          TEXT,
    low_stock_threshold   INTEGER NOT NULL DEFAULT 10,
    image_path            TEXT,
    supplier_id           TEXT,
    code                  TEXT,
    strength              TEXT,
    usage_ar              TEXT
);

CREATE INDEX idx_pharmacy_drugs_clinic ON pharmacy_drugs (clinic_id);
CREATE INDEX idx_pharmacy_drugs_code ON pharmacy_drugs (code);

CREATE TABLE pharmacy_transactions (
    id             TEXT PRIMARY KEY,
    clinic_id      TEXT NOT NULL,
    type           TEXT NOT NULL,
    -- List of the client's own TransactionItem objects (drugId/name/quantity/price/subtotal),
    -- never queried individually on the server.
    items_json     TEXT NOT NULL DEFAULT '[]',
    total_amount   REAL NOT NULL DEFAULT 0,
    date           TEXT NOT NULL,
    customer_name  TEXT,
    handled_by     TEXT,
    created_at     TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_transactions_clinic ON pharmacy_transactions (clinic_id);
