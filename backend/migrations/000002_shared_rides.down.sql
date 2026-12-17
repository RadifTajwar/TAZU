DROP TABLE payments;
DROP TABLE join_requests;
DROP TABLE trips;

ALTER TABLE driver_profiles
    DROP COLUMN vehicle_model,
    MODIFY COLUMN vehicle_plate VARCHAR(20) NOT NULL DEFAULT '';

CREATE TABLE rides (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    rider_id         BIGINT UNSIGNED NOT NULL,
    driver_id        BIGINT UNSIGNED NULL,
    status           ENUM('requested','accepted','in_progress','completed','cancelled') NOT NULL DEFAULT 'requested',
    vehicle_type     ENUM('bike','car') NOT NULL DEFAULT 'bike',
    pickup_lat       DOUBLE       NOT NULL,
    pickup_lng       DOUBLE       NOT NULL,
    pickup_address   VARCHAR(255) NOT NULL DEFAULT '',
    dropoff_lat      DOUBLE       NOT NULL,
    dropoff_lng      DOUBLE       NOT NULL,
    dropoff_address  VARCHAR(255) NOT NULL DEFAULT '',
    distance_meters  INT UNSIGNED NOT NULL DEFAULT 0,
    estimated_fare   BIGINT       NOT NULL DEFAULT 0 COMMENT 'minor units',
    final_fare       BIGINT       NULL     COMMENT 'minor units',
    currency         CHAR(3)      NOT NULL,
    cancel_reason    VARCHAR(255) NULL,
    requested_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    accepted_at      DATETIME(3)  NULL,
    started_at       DATETIME(3)  NULL,
    completed_at     DATETIME(3)  NULL,
    cancelled_at     DATETIME(3)  NULL,
    KEY idx_rides_rider (rider_id, requested_at),
    KEY idx_rides_driver (driver_id, requested_at),
    KEY idx_rides_status (status),
    CONSTRAINT fk_rides_rider  FOREIGN KEY (rider_id)  REFERENCES users(id),
    CONSTRAINT fk_rides_driver FOREIGN KEY (driver_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE payments (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    ride_id     BIGINT UNSIGNED NOT NULL,
    amount      BIGINT       NOT NULL COMMENT 'minor units',
    currency    CHAR(3)      NOT NULL,
    method      ENUM('cash','card','wallet') NOT NULL DEFAULT 'cash',
    status      ENUM('pending','paid','failed','refunded') NOT NULL DEFAULT 'pending',
    created_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    UNIQUE KEY uq_payments_ride (ride_id),
    CONSTRAINT fk_payments_ride FOREIGN KEY (ride_id) REFERENCES rides(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
