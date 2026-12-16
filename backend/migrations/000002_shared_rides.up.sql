-- Shared rides: drivers post trips along a route, riders bid to join part of it.
-- Replaces the on-demand rides table from 000001.

DROP TABLE payments;
DROP TABLE rides;

ALTER TABLE driver_profiles
    ADD COLUMN vehicle_model VARCHAR(60) NOT NULL DEFAULT '' AFTER vehicle_type,
    MODIFY COLUMN vehicle_plate VARCHAR(30) NOT NULL DEFAULT '';

CREATE TABLE trips (
    id                   BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    driver_id            BIGINT UNSIGNED NOT NULL,
    status               ENUM('scheduled','started','completed','cancelled') NOT NULL DEFAULT 'scheduled',
    vehicle_type         ENUM('bike','car') NOT NULL DEFAULT 'bike',
    origin_lat           DOUBLE       NOT NULL,
    origin_lng           DOUBLE       NOT NULL,
    origin_address       VARCHAR(255) NOT NULL DEFAULT '',
    destination_lat      DOUBLE       NOT NULL,
    destination_lng      DOUBLE       NOT NULL,
    destination_address  VARCHAR(255) NOT NULL DEFAULT '',
    waypoints            JSON         NOT NULL COMMENT 'ordered stops: origin, via..., destination',
    distance_meters      INT UNSIGNED NOT NULL DEFAULT 0,
    departure_at         DATETIME(3)  NOT NULL,
    seats_total          TINYINT UNSIGNED NOT NULL DEFAULT 1,
    seats_taken          TINYINT UNSIGNED NOT NULL DEFAULT 0,
    note                 VARCHAR(255) NOT NULL DEFAULT '',
    created_at           DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    started_at           DATETIME(3)  NULL,
    completed_at         DATETIME(3)  NULL,
    cancelled_at         DATETIME(3)  NULL,
    KEY idx_trips_status_departure (status, departure_at),
    KEY idx_trips_driver (driver_id, departure_at),
    CONSTRAINT fk_trips_driver FOREIGN KEY (driver_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE join_requests (
    id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    trip_id           BIGINT UNSIGNED NOT NULL,
    rider_id          BIGINT UNSIGNED NOT NULL,
    status            ENUM('pending','accepted','rejected','withdrawn','cancelled','picked_up','dropped_off') NOT NULL DEFAULT 'pending',
    pickup_lat        DOUBLE       NOT NULL,
    pickup_lng        DOUBLE       NOT NULL,
    pickup_address    VARCHAR(255) NOT NULL DEFAULT '',
    dropoff_lat       DOUBLE       NOT NULL,
    dropoff_lng       DOUBLE       NOT NULL,
    dropoff_address   VARCHAR(255) NOT NULL DEFAULT '',
    pickup_at         DATETIME(3)  NOT NULL COMMENT 'when the rider wants to be picked up',
    distance_meters   INT UNSIGNED NOT NULL DEFAULT 0,
    estimated_fare    BIGINT       NOT NULL COMMENT 'minor units, the suggested bid',
    bid_amount        BIGINT       NOT NULL COMMENT 'minor units, what the rider offers',
    currency          CHAR(3)      NOT NULL,
    message           VARCHAR(255) NOT NULL DEFAULT '',
    created_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    decided_at        DATETIME(3)  NULL,
    picked_up_at      DATETIME(3)  NULL,
    dropped_off_at    DATETIME(3)  NULL,
    KEY idx_join_trip (trip_id, status),
    KEY idx_join_rider (rider_id, created_at),
    CONSTRAINT fk_join_trip  FOREIGN KEY (trip_id)  REFERENCES trips(id),
    CONSTRAINT fk_join_rider FOREIGN KEY (rider_id) REFERENCES users(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE payments (
    id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
    join_request_id  BIGINT UNSIGNED NOT NULL,
    amount           BIGINT       NOT NULL COMMENT 'minor units',
    currency         CHAR(3)      NOT NULL,
    method           ENUM('cash','card','wallet') NOT NULL DEFAULT 'cash',
    status           ENUM('pending','paid','failed','refunded') NOT NULL DEFAULT 'pending',
    created_at       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    UNIQUE KEY uq_payments_join (join_request_id),
    CONSTRAINT fk_payments_join FOREIGN KEY (join_request_id) REFERENCES join_requests(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
