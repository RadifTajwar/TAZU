DROP TABLE driver_document_files;
DROP TABLE driver_documents;
ALTER TABLE driver_profiles
    DROP COLUMN verified_at,
    DROP COLUMN submitted_at,
    DROP COLUMN review_note,
    DROP COLUMN verification_status;
