CREATE TABLE pharmacy_suppliers (
    id              TEXT PRIMARY KEY,
    clinic_id       TEXT NOT NULL,
    name            TEXT NOT NULL,
    contact_number  TEXT,
    email           TEXT,
    address         TEXT,
    notes           TEXT
);

CREATE INDEX idx_pharmacy_suppliers_clinic ON pharmacy_suppliers (clinic_id);

-- Unifies the client's own local `formCategories`/`drugCategories` string lists into one
-- table distinguished by `type` ('form' or 'drug') — the same shape the client's own SQLite
-- cache already uses. `name` is the natural key: a drug references its category by name, not
-- by id, so there is no separate `id` column here.
CREATE TABLE pharmacy_categories (
    clinic_id  TEXT NOT NULL,
    type       TEXT NOT NULL,
    name       TEXT NOT NULL,
    PRIMARY KEY (clinic_id, type, name)
);

CREATE INDEX idx_pharmacy_categories_clinic_type ON pharmacy_categories (clinic_id, type);

-- Storage locations (a drug's `box` field). `name` is the natural key, same reasoning as
-- pharmacy_categories above.
CREATE TABLE pharmacy_boxes (
    clinic_id  TEXT NOT NULL,
    name       TEXT NOT NULL,
    PRIMARY KEY (clinic_id, name)
);
