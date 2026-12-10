-- Customer accounts for credit ("آجل") sales: a pharmacy sells on credit to known customers and
-- they pay it off over time. A customer's balance is their credit sales, less the returns of
-- those sales, less their payments. Sales also get a short sequential invoice number per clinic.

ALTER TABLE pharmacy_transactions ADD COLUMN customer_id TEXT NULL;

CREATE TABLE pharmacy_customers (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    name          TEXT NOT NULL,
    phone         TEXT,
    notes         TEXT,
    credit_limit  REAL,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_customers_clinic ON pharmacy_customers (clinic_id, name);

CREATE TABLE pharmacy_customer_payments (
    id            TEXT PRIMARY KEY,
    clinic_id     TEXT NOT NULL,
    customer_id   TEXT NOT NULL,
    amount        REAL NOT NULL,
    note          TEXT,
    reference_id  TEXT,
    user_name     TEXT,
    created_at    TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_customer_payments_customer ON pharmacy_customer_payments (clinic_id, customer_id);
CREATE INDEX idx_pharmacy_transactions_customer ON pharmacy_transactions (clinic_id, customer_id);

CREATE TABLE pharmacy_counters (
    clinic_id  TEXT NOT NULL,
    name       TEXT NOT NULL,
    value      INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (clinic_id, name)
);
