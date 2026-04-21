-- =============================================================================
-- BRONZE LAYER — Raw GTFS staging tables
-- One schema per GTFS source. Data loaded as-is from files, no transformation.
-- All columns VARCHAR to match raw CSV content exactly.
-- ETL metadata columns added to every table for traceability.
-- =============================================================================

USE StockholmTransit;
GO

-- -----------------------------------------------------------------------------
-- Schema
-- -----------------------------------------------------------------------------
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'bronze')
    EXEC('CREATE SCHEMA bronze');
GO

-- -----------------------------------------------------------------------------
-- bronze.load_log
-- One row per file loaded. Referenced by etl_load_id in all bronze tables.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('bronze.load_log', 'U') IS NULL
CREATE TABLE bronze.load_log (
    load_id         INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key      VARCHAR(20)         NOT NULL,   -- 'pre_covid', 'peak_covid' etc.
    snapshot_date   DATE                NOT NULL,   -- e.g. 2020-03-09
    source_file     VARCHAR(255)        NOT NULL,   -- e.g. sl_2020-03-09.zip
    gtfs_file       VARCHAR(100)        NOT NULL,   -- e.g. stops.txt
    rows_loaded     INT                 NULL,
    loaded_at       DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME(),
    loaded_by       VARCHAR(100)        NOT NULL DEFAULT SYSTEM_USER
);
GO

-- -----------------------------------------------------------------------------
-- bronze.routes
-- -----------------------------------------------------------------------------
IF OBJECT_ID('bronze.routes', 'U') IS NULL
CREATE TABLE bronze.routes (
    etl_load_id         INT             NOT NULL,   -- FK to bronze.load_log
    snapshot_date       DATE            NOT NULL,
    period_key          VARCHAR(20)     NOT NULL,
    -- GTFS columns (all VARCHAR - no transformation at bronze)
    route_id            VARCHAR(50)     NOT NULL,
    agency_id           VARCHAR(50)     NULL,
    route_short_name    VARCHAR(50)     NULL,
    route_long_name     VARCHAR(255)    NULL,
    route_type          VARCHAR(10)     NULL,   -- 0=tram,1=metro,2=rail,3=bus
    route_color         VARCHAR(10)     NULL,
    route_text_color    VARCHAR(10)     NULL
);
GO

-- -----------------------------------------------------------------------------
-- bronze.trips
-- -----------------------------------------------------------------------------
IF OBJECT_ID('bronze.trips', 'U') IS NULL
CREATE TABLE bronze.trips (
    etl_load_id         INT             NOT NULL,
    snapshot_date       DATE            NOT NULL,
    period_key          VARCHAR(20)     NOT NULL,
    -- GTFS columns
    route_id            VARCHAR(50)     NOT NULL,
    service_id          VARCHAR(50)     NOT NULL,
    trip_id             VARCHAR(100)    NOT NULL,
    trip_headsign       VARCHAR(255)    NULL,
    direction_id        VARCHAR(5)      NULL,
    shape_id            VARCHAR(50)     NULL
);
GO

-- -----------------------------------------------------------------------------
-- bronze.stop_times
-- NOTE: This is the largest table. For SL one snapshot ~ 2-3M rows.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('bronze.stop_times', 'U') IS NULL
CREATE TABLE bronze.stop_times (
    etl_load_id         INT             NOT NULL,
    snapshot_date       DATE            NOT NULL,
    period_key          VARCHAR(20)     NOT NULL,
    -- GTFS columns
    trip_id             VARCHAR(100)    NOT NULL,
    arrival_time        VARCHAR(10)     NULL,   -- HH:MM:SS, can exceed 24:00
    departure_time      VARCHAR(10)     NULL,
    stop_id             VARCHAR(50)     NOT NULL,
    stop_sequence       INT             NULL,
    pickup_type         VARCHAR(5)      NULL,
    drop_off_type       VARCHAR(5)      NULL
);
GO

-- -----------------------------------------------------------------------------
-- bronze.stops
-- -----------------------------------------------------------------------------
IF OBJECT_ID('bronze.stops', 'U') IS NULL
CREATE TABLE bronze.stops (
    etl_load_id         INT             NOT NULL,
    snapshot_date       DATE            NOT NULL,
    period_key          VARCHAR(20)     NOT NULL,
    -- GTFS columns
    stop_id             VARCHAR(50)     NOT NULL,
    stop_name           VARCHAR(255)    NULL,
    stop_lat            VARCHAR(20)     NULL,
    stop_lon            VARCHAR(20)     NULL,
    location_type       VARCHAR(5)      NULL,   -- 0=stop, 1=station
    parent_station      VARCHAR(50)     NULL,
    stop_area_id        VARCHAR(50)     NULL    -- SL-specific extension field
);
GO

-- -----------------------------------------------------------------------------
-- bronze.calendar_dates
-- Service exceptions (which trips run on which dates)
-- -----------------------------------------------------------------------------
IF OBJECT_ID('bronze.calendar_dates', 'U') IS NULL
CREATE TABLE bronze.calendar_dates (
    etl_load_id         INT             NOT NULL,
    snapshot_date       DATE            NOT NULL,
    period_key          VARCHAR(20)     NOT NULL,
    -- GTFS columns
    service_id          VARCHAR(50)     NOT NULL,
    [date]              VARCHAR(10)     NOT NULL,   -- YYYYMMDD
    exception_type      VARCHAR(5)      NOT NULL    -- 1=added, 2=removed
);
GO

PRINT 'Bronze layer created successfully.';
GO
