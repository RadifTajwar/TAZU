ALTER TABLE join_requests DROP COLUMN road_distance;

ALTER TABLE trips
    DROP COLUMN road_route,
    DROP COLUMN duration_seconds,
    DROP COLUMN route_polyline;
