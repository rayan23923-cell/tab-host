-- Supplier accounts: a delivery can be bought on credit ("آجل") from a supplier, and the pharmacy
-- pays it off over time. A supplier's balance is their credit receipts less the payments to them.
-- Receipts already record payment_method; before this, every receipt counted as paid.

CREATE TABLE pharmacy_supplier_payments (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    supplier_id   TEXT NOT NULL,
    amount        REAL NOT NULL,
    method        TEXT NOT NULL DEFAULT 'cash',
    note          TEXT,
    user_name     TEXT,
    created_at    TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_supplier_payments_supplier ON pharmacy_supplier_payments (clinic_id, supplier_id);
CREATE INDEX idx_pharmacy_transactions_supplier ON pharmacy_transactions (clinic_id, supplier_id);

-- Cash shifts ("الوردية"): one open shift per clinic at a time. On close, the cash the drawer
-- should hold is worked out from the shift's sales, returns and payments, and compared with the
-- cash counted.
CREATE TABLE pharmacy_shifts (
    id             TEXT PRIMARY KEY,
    clinic_id      TEXT NOT NULL,
    opened_at      TEXT NOT NULL,
    opened_by      TEXT,
    opening_cash   REAL NOT NULL DEFAULT 0,
    closed_at      TEXT,
    closed_by      TEXT,
    counted_cash   REAL,
    expected_cash  REAL,
    summary        TEXT,
    notes          TEXT
);

CREATE INDEX idx_pharmacy_shifts_clinic ON pharmacy_shifts (clinic_id, opened_at);
