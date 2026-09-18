-- Comma-joined doctor ids (always simple UUIDs, never containing a comma) explicitly granted
-- collaborative access to a case, in addition to its assigned/creating doctor.
ALTER TABLE patients ADD COLUMN shared_with_doctor_ids TEXT NOT NULL DEFAULT '';
