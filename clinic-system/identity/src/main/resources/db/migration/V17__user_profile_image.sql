-- clinic_users.profile_image already exists (varchar); from this version on it stores the
-- storage path of an uploaded profile image (see UserProfileImageStorage) rather than a Google
-- Drive file id. This new column tracks the content type of that stored file so it can be
-- served back with the right Content-Type header, mirroring patient_files.content_type.
ALTER TABLE clinic_users ADD COLUMN profile_image_content_type TEXT NULL;
