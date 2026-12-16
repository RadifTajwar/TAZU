CREATE TABLE users (
    id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    phone       VARCHAR(20)     NOT NULL,
    name        VARCHAR(100)    NOT NULL DEFAULT '',
    role        ENUM('rider','driver','admin') NOT NULL DEFAULT 'rider',
    fcm_token   VARCHAR(255)    NULL,
    created_at  DATETIME(3)     NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at  DATETIME(3)     NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    UNIQUE KEY uq_users_phone_role (phone, role)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE driver_profiles (
    user_id        BIGINT UNSIGNED NOT NULL PRIMARY KEY,
    vehicle_type   ENUM('bike','car') NOT NULL DEFAULT 'bike',
    vehicle_plate  VARCHAR(20)  NOT NULL DEFAULT '',
    rating         DECIMAL(3,2) NOT NULL DEFAULT 5.00,
    created_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_driver_profiles_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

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
