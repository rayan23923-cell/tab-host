-- One row per clinic + role that a clinic has explicitly customized. A role with no row here
-- has not been customized: the client falls back to its own built-in default template for it.
CREATE TABLE role_templates (
    clinic_id        TEXT NOT NULL,
    role             TEXT NOT NULL,
    permissions_csv  TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (clinic_id, role)
);
