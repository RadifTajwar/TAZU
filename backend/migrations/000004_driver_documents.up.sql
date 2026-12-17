-- Driver documents: a driver uploads their papers and can only drive once an admin approves them.

ALTER TABLE driver_profiles
    ADD COLUMN verification_status ENUM('new','in_review','approved','rejected') NOT NULL DEFAULT 'new' AFTER rating,
    ADD COLUMN review_note  VARCHAR(255) NOT NULL DEFAULT '' AFTER verification_status,
    ADD COLUMN submitted_at DATETIME(3) NULL AFTER review_note,
    ADD COLUMN verified_at  DATETIME(3) NULL AFTER submitted_at;

CREATE TABLE driver_documents (
    id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    user_id        BIGINT UNSIGNED NOT NULL,
    doc_type       VARCHAR(40)  NOT NULL COMMENT 'see driverdocs.Catalog',
    number         VARCHAR(40)  NOT NULL DEFAULT '',
    expires_on     DATE         NULL,
    status         ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
    reject_reason  VARCHAR(255) NOT NULL DEFAULT '',
    created_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    reviewed_at    DATETIME(3)  NULL,
    UNIQUE KEY uq_driver_documents (user_id, doc_type),
    CONSTRAINT fk_driver_documents_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE driver_document_files (
    id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    document_id   BIGINT UNSIGNED NOT NULL,
    side          VARCHAR(10)  NOT NULL COMMENT 'front, back or photo',
    storage_key   VARCHAR(120) NOT NULL,
    content_type  VARCHAR(60)  NOT NULL,
    size_bytes    INT UNSIGNED NOT NULL,
    created_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    UNIQUE KEY uq_driver_document_files (document_id, side),
    CONSTRAINT fk_driver_document_files_doc FOREIGN KEY (document_id) REFERENCES driver_documents(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
