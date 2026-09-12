CREATE TABLE clinics (
    id            TEXT PRIMARY KEY,
    name          TEXT NOT NULL,
    is_active     INTEGER NOT NULL DEFAULT 1,
    address       TEXT NOT NULL DEFAULT '',
    phone         TEXT NOT NULL DEFAULT '',
    settings_json TEXT NOT NULL DEFAULT '{}',
    created_at    TEXT NOT NULL
);

CREATE TABLE clinic_users (
    id               TEXT PRIMARY KEY,
    clinic_id        TEXT NOT NULL REFERENCES clinics(id),
    username         TEXT NOT NULL,
    email            TEXT NOT NULL UNIQUE,
    password_hash    TEXT NOT NULL,
    default_role     TEXT NOT NULL,
    permissions_csv  TEXT NOT NULL DEFAULT '',
    is_super_admin   INTEGER NOT NULL DEFAULT 0,
    is_active        INTEGER NOT NULL DEFAULT 1,
    language         TEXT NOT NULL DEFAULT 'en',
    profile_image    TEXT,
    created_at       TEXT NOT NULL,
    updated_at       TEXT NOT NULL
);

CREATE INDEX idx_clinic_users_clinic ON clinic_users (clinic_id);

CREATE TABLE refresh_tokens (
    id              TEXT PRIMARY KEY,
    clinic_user_id  TEXT NOT NULL REFERENCES clinic_users(id),
    token_hash      TEXT NOT NULL UNIQUE,
    issued_at       TEXT NOT NULL,
    expires_at      TEXT NOT NULL,
    revoked_at      TEXT
);

CREATE INDEX idx_refresh_tokens_clinic_user ON refresh_tokens (clinic_user_id);
