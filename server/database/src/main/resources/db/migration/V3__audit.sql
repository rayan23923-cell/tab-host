CREATE TABLE audit_logs (
    id          TEXT PRIMARY KEY,
    user_id     TEXT NOT NULL,
    device_id   TEXT NOT NULL DEFAULT '',
    action      TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id   TEXT NOT NULL,
    occurred_at TEXT NOT NULL,
    old_value   TEXT NULL,
    new_value   TEXT NULL,
    ip_address  TEXT NOT NULL DEFAULT ''
);

-- Read pattern is always "history for this entity" or "history for this user" — index both.
CREATE INDEX idx_audit_logs_entity ON audit_logs (entity_type, entity_id);
CREATE INDEX idx_audit_logs_user ON audit_logs (user_id);
