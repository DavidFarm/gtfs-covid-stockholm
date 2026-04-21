-- =============================================================================
-- 04_bronze_to_silver.sql
-- Transform bronze raw data into typed, cleaned silver tables.
-- Run after all bronze loads are complete.
-- Safe to re-run: truncates silver tables before reloading.
-- =============================================================================

USE StockholmTransit;
GO

-- -----------------------------------------------------------------------------
-- silver.routes — typed and cleaned
-- -----------------------------------------------------------------------------
TRUNCATE TABLE silver.routes;

INSERT INTO silver.routes (
    period_key, snapshot_date, route_id,
    route_short_name, route_long_name, route_type,
    transport_mode, etl_load_id
)
SELECT
    b.period_key,
    b.snapshot_date,
    b.route_id,
    NULLIF(LTRIM(RTRIM(b.route_short_name)), ''),
    NULLIF(LTRIM(RTRIM(b.route_long_name)), ''),
    TRY_CAST(b.route_type AS TINYINT),
    -- Derive human-readable transport mode from GTFS route_type
    CASE TRY_CAST(b.route_type AS TINYINT)
        WHEN 0 THEN 'Tram'
        WHEN 1 THEN 'Metro'
        WHEN 2 THEN 'Train'
        WHEN 3 THEN 'Bus'
        WHEN 4 THEN 'Ferry'
        WHEN 7 THEN 'Funicular'
        ELSE 'Unknown'
    END,
    b.etl_load_id
FROM bronze.routes b
-- Deduplicate: keep one row per period+route
WHERE b.etl_load_id = (
    SELECT MIN(b2.etl_load_id)
    FROM bronze.routes b2
    WHERE b2.period_key = b.period_key
      AND b2.route_id   = b.route_id
);

PRINT CONCAT('silver.routes loaded: ', @@ROWCOUNT, ' rows');
GO

-- -----------------------------------------------------------------------------
-- silver.stops — lat/lon properly cast to FLOAT
-- -----------------------------------------------------------------------------
TRUNCATE TABLE silver.stops;

INSERT INTO silver.stops (
    period_key, snapshot_date, stop_id, stop_name,
    stop_lat, stop_lon, location_type,
    parent_station, stop_area_id, etl_load_id
)
SELECT
    b.period_key,
    b.snapshot_date,
    b.stop_id,
    NULLIF(LTRIM(RTRIM(b.stop_name)), ''),
    TRY_CAST(b.stop_lat AS FLOAT),
    TRY_CAST(b.stop_lon AS FLOAT),
    TRY_CAST(b.location_type AS TINYINT),
    NULLIF(b.parent_station, ''),
    NULLIF(b.stop_area_id, ''),
    b.etl_load_id
FROM bronze.stops b
WHERE b.etl_load_id = (
    SELECT MIN(b2.etl_load_id)
    FROM bronze.stops b2
    WHERE b2.period_key = b.period_key
      AND b2.stop_id    = b.stop_id
);

PRINT CONCAT('silver.stops loaded: ', @@ROWCOUNT, ' rows');
GO

-- -----------------------------------------------------------------------------
-- silver.trips
-- -----------------------------------------------------------------------------
TRUNCATE TABLE silver.trips;

INSERT INTO silver.trips (
    period_key, snapshot_date, trip_id,
    route_id, service_id, direction_id, etl_load_id
)
SELECT
    b.period_key,
    b.snapshot_date,
    b.trip_id,
    b.route_id,
    b.service_id,
    TRY_CAST(b.direction_id AS TINYINT),
    b.etl_load_id
FROM bronze.trips b
WHERE b.etl_load_id = (
    SELECT MIN(b2.etl_load_id)
    FROM bronze.trips b2
    WHERE b2.period_key = b.period_key
      AND b2.trip_id    = b.trip_id
);

PRINT CONCAT('silver.trips loaded: ', @@ROWCOUNT, ' rows');
GO

-- -----------------------------------------------------------------------------
-- silver.departures
-- First stop of each trip (stop_sequence = 1), morning window only.
-- Parses departure hour and minute as typed integers.
-- Handles GTFS times > 24:00 (overnight services) by parsing hour from string.
-- -----------------------------------------------------------------------------
TRUNCATE TABLE silver.departures;

INSERT INTO silver.departures (
    period_key, snapshot_date, trip_id, route_id,
    stop_id, departure_time, departure_hour, departure_minute,
    etl_load_id
)
SELECT
    st.period_key,
    st.snapshot_date,
    st.trip_id,
    t.route_id,
    st.stop_id,
    st.departure_time,
    TRY_CAST(LEFT(st.departure_time, 2) AS TINYINT)    AS departure_hour,
    TRY_CAST(SUBSTRING(st.departure_time, 4, 2) AS TINYINT) AS departure_minute,
    st.etl_load_id
FROM bronze.stop_times st
INNER JOIN bronze.trips t
    ON  t.period_key = st.period_key
    AND t.trip_id    = st.trip_id
WHERE
    st.stop_sequence = '1'                              -- first stop of trip only
    AND TRY_CAST(LEFT(st.departure_time, 2) AS TINYINT)
        BETWEEN 6 AND 9;                                -- morning window 06-09

PRINT CONCAT('silver.departures loaded: ', @@ROWCOUNT, ' rows');
GO
