CREATE TABLE users (
    id            TEXT PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    full_name     TEXT NOT NULL,
    is_active     INTEGER NOT NULL DEFAULT 1,
    created_at    TEXT NOT NULL,
    updated_at    TEXT NOT NULL
);

CREATE TABLE roles (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL UNIQUE,
    description TEXT NOT NULL DEFAULT ''
);

CREATE TABLE permissions (
    id          TEXT PRIMARY KEY,
    code        TEXT NOT NULL UNIQUE,
    description TEXT NOT NULL DEFAULT ''
);

CREATE TABLE role_permissions (
    role_id       TEXT NOT NULL REFERENCES roles(id),
    permission_id TEXT NOT NULL REFERENCES permissions(id),
    PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE user_roles (
    user_id TEXT NOT NULL REFERENCES users(id),
    role_id TEXT NOT NULL REFERENCES roles(id),
    PRIMARY KEY (user_id, role_id)
);

CREATE TABLE devices (
    id             TEXT PRIMARY KEY,
    user_id        TEXT NOT NULL REFERENCES users(id),
    device_type    TEXT NOT NULL,
    device_name    TEXT NOT NULL DEFAULT '',
    app_version    TEXT NOT NULL DEFAULT '',
    os_version     TEXT NOT NULL DEFAULT '',
    last_seen_at   TEXT NOT NULL,
    created_at     TEXT NOT NULL
);

CREATE TABLE refresh_tokens (
    id          TEXT PRIMARY KEY,
    user_id     TEXT NOT NULL REFERENCES users(id),
    device_id   TEXT NOT NULL REFERENCES devices(id),
    token_hash  TEXT NOT NULL UNIQUE,
    issued_at   TEXT NOT NULL,
    expires_at  TEXT NOT NULL,
    revoked_at  TEXT NULL
);

-- Seed the permission catalog named in the spec. New permissions are added by inserting
-- rows (a later migration, or an admin endpoint) — never by touching application code.
INSERT INTO permissions (id, code, description) VALUES
    ('perm-patients-read',     'patients.read',     'View patient records'),
    ('perm-patients-create',   'patients.create',   'Create new patients'),
    ('perm-patients-update',   'patients.update',   'Edit patient records'),
    ('perm-patients-delete',   'patients.delete',   'Delete patient records'),
    ('perm-appointments-read', 'appointments.read', 'View appointments'),
    ('perm-appointments-create', 'appointments.create', 'Create appointments'),
    ('perm-appointments-update', 'appointments.update', 'Edit appointments'),
    ('perm-treatments-create', 'treatments.create', 'Create treatments'),
    ('perm-treatments-approve', 'treatments.approve', 'Approve student treatments (supervisor)'),
    ('perm-users-manage',      'users.manage',      'Manage users, roles and permissions'),
    ('perm-reports-view',      'reports.view',      'View reports');

-- A single built-in ADMIN role holding every seeded permission, so there is always at
-- least one role capable of managing the system. Clinic-specific roles (doctor, student,
-- supervisor, ...) are created through the API once real staff data exists, not seeded here.
INSERT INTO roles (id, name, description) VALUES
    ('role-admin', 'ADMIN', 'Full system access');

INSERT INTO role_permissions (role_id, permission_id)
SELECT 'role-admin', id FROM permissions;
