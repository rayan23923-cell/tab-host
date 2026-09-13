-- pharmacy_drugs.image_path already exists (varchar); from this version on it stores the
-- storage path of an uploaded image (see PharmacyDrugImageStorage) rather than a client-supplied
-- arbitrary string. This new column tracks the content type of that stored file so it can be
-- served back with the right Content-Type header, mirroring clinic_users.profile_image_content_type.
ALTER TABLE pharmacy_drugs ADD COLUMN image_content_type TEXT NULL;
