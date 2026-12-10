-- Per-batch stock: each delivery of a drug becomes its own batch with its own expiry date,
-- quantity and purchase price. pharmacy_drugs.quantity / batch_number / expiration_date stay as a
-- cached summary (total quantity, nearest-expiry batch) so older clients keep working.
-- All quantities are in the drug's smallest sellable unit (units_per_pack units make one pack).

ALTER TABLE pharmacy_drugs ADD COLUMN generic_name TEXT NULL;
ALTER TABLE pharmacy_drugs ADD COLUMN units_per_pack INTEGER NOT NULL DEFAULT 1;
ALTER TABLE pharmacy_drugs ADD COLUMN unit_name TEXT NULL;
ALTER TABLE pharmacy_drugs ADD COLUMN unit_price REAL NULL;

ALTER TABLE pharmacy_transactions ADD COLUMN discount REAL NOT NULL DEFAULT 0;
ALTER TABLE pharmacy_transactions ADD COLUMN cost_amount REAL NOT NULL DEFAULT 0;
ALTER TABLE pharmacy_transactions ADD COLUMN payment_method TEXT NULL;
ALTER TABLE pharmacy_transactions ADD COLUMN patient_id TEXT NULL;
ALTER TABLE pharmacy_transactions ADD COLUMN prescription_id TEXT NULL;
ALTER TABLE pharmacy_transactions ADD COLUMN reference_id TEXT NULL;
ALTER TABLE pharmacy_transactions ADD COLUMN supplier_id TEXT NULL;
ALTER TABLE pharmacy_transactions ADD COLUMN invoice_number TEXT NULL;

CREATE TABLE pharmacy_batches (
    id                TEXT PRIMARY KEY,
    clinic_id         TEXT NOT NULL,
    drug_id           TEXT NOT NULL,
    batch_number      TEXT,
    expiry_date       TEXT,
    quantity          INTEGER NOT NULL DEFAULT 0,
    initial_quantity  INTEGER NOT NULL DEFAULT 0,
    purchase_price    REAL NOT NULL DEFAULT 0,
    supplier_id       TEXT,
    invoice_number    TEXT,
    received_at       TEXT NOT NULL,
    created_at        TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_batches_drug ON pharmacy_batches (clinic_id, drug_id);
CREATE INDEX idx_pharmacy_batches_expiry ON pharmacy_batches (clinic_id, expiry_date);

CREATE TABLE pharmacy_stock_movements (
    id              TEXT PRIMARY KEY,
    clinic_id       TEXT NOT NULL,
    drug_id         TEXT NOT NULL,
    batch_id        TEXT,
    type            TEXT NOT NULL,
    quantity_delta  INTEGER NOT NULL,
    unit_cost       REAL,
    unit_price      REAL,
    reason          TEXT,
    reference_id    TEXT,
    user_id         TEXT,
    user_name       TEXT,
    created_at      TEXT NOT NULL
);

CREATE INDEX idx_pharmacy_movements_clinic ON pharmacy_stock_movements (clinic_id, created_at);
CREATE INDEX idx_pharmacy_movements_drug ON pharmacy_stock_movements (drug_id);
CREATE INDEX idx_pharmacy_movements_reference ON pharmacy_stock_movements (reference_id);

CREATE TABLE pharmacy_drug_barcodes (
    clinic_id  TEXT NOT NULL,
    barcode    TEXT NOT NULL,
    drug_id    TEXT NOT NULL,
    PRIMARY KEY (clinic_id, barcode)
);

CREATE INDEX idx_pharmacy_barcodes_drug ON pharmacy_drug_barcodes (drug_id);

-- Every existing drug with stock becomes one opening batch carrying its current batch number,
-- expiry date, quantity and purchase price, so no stock is lost in the switch.
INSERT INTO pharmacy_batches (id, clinic_id, drug_id, batch_number, expiry_date, quantity, initial_quantity, purchase_price, supplier_id, invoice_number, received_at, created_at)
SELECT 'opening-' || id, clinic_id, id, batch_number, substr(expiration_date, 1, 10), quantity, quantity, purchase_price, supplier_id, NULL,
       strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
FROM pharmacy_drugs WHERE quantity > 0;

INSERT INTO pharmacy_stock_movements (id, clinic_id, drug_id, batch_id, type, quantity_delta, unit_cost, unit_price, reason, reference_id, user_id, user_name, created_at)
SELECT 'opening-' || id, clinic_id, id, 'opening-' || id, 'opening', quantity, purchase_price, NULL, 'Opening balance', NULL, NULL, NULL,
       strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
FROM pharmacy_drugs WHERE quantity > 0;

INSERT OR IGNORE INTO pharmacy_drug_barcodes (clinic_id, barcode, drug_id)
SELECT clinic_id, barcode, id FROM pharmacy_drugs WHERE barcode IS NOT NULL AND barcode <> '';
