CREATE TABLE audit_logs (
    id          TEXT PRIMARY KEY,
    clinic_id   TEXT NOT NULL,
    user_id     TEXT NOT NULL,
    action      TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id   TEXT NOT NULL,
    occurred_at TEXT NOT NULL,
    old_value   TEXT NULL,
    new_value   TEXT NULL,
    ip_address  TEXT NOT NULL DEFAULT ''
);

-- Read pattern is always "history for this entity within a clinic" or "history for a clinic" — index both.
CREATE INDEX idx_audit_logs_clinic_entity ON audit_logs (clinic_id, entity_type, entity_id);
CREATE INDEX idx_audit_logs_clinic ON audit_logs (clinic_id);
