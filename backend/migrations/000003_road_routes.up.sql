-- Road routes: trips keep the road path (encoded polyline) and travel time from
-- the routing provider; distances become road distances.
ALTER TABLE trips
    ADD COLUMN route_polyline   MEDIUMTEXT   NULL AFTER waypoints,
    ADD COLUMN duration_seconds INT UNSIGNED NOT NULL DEFAULT 0 AFTER distance_meters,
    ADD COLUMN road_route       BOOLEAN      NOT NULL DEFAULT FALSE AFTER duration_seconds;

ALTER TABLE join_requests
    ADD COLUMN road_distance BOOLEAN NOT NULL DEFAULT FALSE AFTER distance_meters;
