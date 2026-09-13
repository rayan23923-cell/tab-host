CREATE TABLE appointments (
    id                  TEXT PRIMARY KEY,
    clinic_id           TEXT NOT NULL,
    patient_id          TEXT,
    patient_name        TEXT NOT NULL,
    doctor_id           TEXT,
    doctor_name         TEXT,
    scheduled_at        TEXT NOT NULL,
    duration_minutes    INTEGER NOT NULL DEFAULT 30,
    status              TEXT NOT NULL DEFAULT 'scheduled',
    notes               TEXT NOT NULL DEFAULT '',
    -- Null until a reminder has actually gone out for this appointment (see SmsReminderSender
    -- in clinic-host) — the timestamp itself, not a boolean, so re-sending is a deliberate
    -- decision by whatever schedules reminders, not something that happens by accident on retry.
    reminder_sent_at    TEXT,
    created_by_id       TEXT,
    created_at          TEXT NOT NULL,
    updated_at          TEXT NOT NULL
);

CREATE INDEX idx_appointments_clinic ON appointments (clinic_id);
CREATE INDEX idx_appointments_clinic_scheduled ON appointments (clinic_id, scheduled_at);
CREATE INDEX idx_appointments_patient ON appointments (patient_id);
