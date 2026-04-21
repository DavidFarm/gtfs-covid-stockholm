-- =============================================================================
-- SILVER LAYER — Cleaned, typed, and deduplicated data
-- Transformed from bronze. Proper data types. Business keys validated.
-- One row per unique entity per snapshot period.
-- =============================================================================

USE StockholmTransit;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'silver')
    EXEC('CREATE SCHEMA silver');
GO

-- -----------------------------------------------------------------------------
-- silver.dim_period
-- The four analysis periods. Small reference table, populated manually.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.dim_period', 'U') IS NULL
CREATE TABLE silver.dim_period (
    period_key          VARCHAR(20)     NOT NULL PRIMARY KEY,
    period_label        VARCHAR(50)     NOT NULL,   -- human-readable
    snapshot_date       DATE            NOT NULL,
    covid_phase         VARCHAR(30)     NOT NULL,   -- 'pre','peak','late','post'
    sort_order          TINYINT         NOT NULL
);
GO

-- Seed the period dimension
IF NOT EXISTS (SELECT 1 FROM silver.dim_period WHERE period_key = 'pre_covid')
INSERT INTO silver.dim_period VALUES
    ('pre_covid',   'Pre-COVID (Mar 2020)',      '2020-03-09', 'pre',  1),
    ('peak_covid',  'Peak COVID (Apr 2020)',      '2020-04-08', 'peak', 2),
    ('late_covid',  'Late COVID (Apr 2021)',      '2021-04-07', 'late', 3),
    ('post_covid',  'Post-COVID (Apr 2024)',      '2024-04-10', 'post', 4);
GO

-- -----------------------------------------------------------------------------
-- silver.routes
-- One row per route per period. Typed and cleaned.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.routes', 'U') IS NULL
CREATE TABLE silver.routes (
    route_sk            INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key          VARCHAR(20)         NOT NULL,
    snapshot_date       DATE                NOT NULL,
    route_id            VARCHAR(50)         NOT NULL,
    route_short_name    VARCHAR(50)         NULL,
    route_long_name     VARCHAR(255)        NULL,
    route_type          TINYINT             NULL,   -- typed from VARCHAR
    transport_mode      VARCHAR(20)         NULL,   -- derived: Bus/Metro/Train/Tram
    etl_load_id         INT                 NOT NULL,
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT uq_silver_routes UNIQUE (period_key, route_id)
);
GO

-- -----------------------------------------------------------------------------
-- silver.stops
-- One row per stop per period. Lat/lon properly typed as FLOAT.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.stops', 'U') IS NULL
CREATE TABLE silver.stops (
    stop_sk             INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key          VARCHAR(20)         NOT NULL,
    snapshot_date       DATE                NOT NULL,
    stop_id             VARCHAR(50)         NOT NULL,
    stop_name           VARCHAR(255)        NULL,
    stop_lat            FLOAT               NULL,
    stop_lon            FLOAT               NULL,
    location_type       TINYINT             NULL,
    parent_station      VARCHAR(50)         NULL,
    stop_area_id        VARCHAR(50)         NULL,
    etl_load_id         INT                 NOT NULL,
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT uq_silver_stops UNIQUE (period_key, stop_id)
);
GO

-- -----------------------------------------------------------------------------
-- silver.trips
-- One row per trip per period.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.trips', 'U') IS NULL
CREATE TABLE silver.trips (
    trip_sk             INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key          VARCHAR(20)         NOT NULL,
    snapshot_date       DATE                NOT NULL,
    trip_id             VARCHAR(100)        NOT NULL,
    route_id            VARCHAR(50)         NOT NULL,
    service_id          VARCHAR(50)         NOT NULL,
    direction_id        TINYINT             NULL,
    etl_load_id         INT                 NOT NULL,
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT uq_silver_trips UNIQUE (period_key, trip_id)
);
GO

-- -----------------------------------------------------------------------------
-- silver.departures
-- First stop of each trip in the morning window only (06:00-09:59).
-- This is the core analytical table at the silver layer.
-- departure_hour is properly typed as TINYINT for easy filtering.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.departures', 'U') IS NULL
CREATE TABLE silver.departures (
    departure_sk        INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key          VARCHAR(20)         NOT NULL,
    snapshot_date       DATE                NOT NULL,
    trip_id             VARCHAR(100)        NOT NULL,
    route_id            VARCHAR(50)         NOT NULL,
    stop_id             VARCHAR(50)         NOT NULL,
    departure_time      VARCHAR(10)         NOT NULL,   -- raw HH:MM:SS kept for reference
    departure_hour      TINYINT             NOT NULL,   -- 6, 7, 8, or 9
    departure_minute    TINYINT             NOT NULL,
    etl_load_id         INT                 NOT NULL,
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

CREATE INDEX ix_silver_departures_period_route
    ON silver.departures (period_key, route_id, departure_hour);
GO

-- =============================================================================
-- SCB DeSO PLACEHOLDER TABLES
-- Will be populated in Phase 4. Schema designed now to inform the join strategy.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- silver.deso_areas
-- One row per DeSO area. Polygon geometry stored as WKT for now
-- (can be upgraded to geometry type if spatial queries needed).
-- Source: SCB open geodata WFS service.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.deso_areas', 'U') IS NULL
CREATE TABLE silver.deso_areas (
    deso_sk             INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    deso_id             VARCHAR(20)         NOT NULL UNIQUE,  -- e.g. '0180C1010'
    deso_name           VARCHAR(255)        NULL,
    municipality_code   VARCHAR(10)         NULL,
    municipality_name   VARCHAR(100)        NULL,
    region_code         VARCHAR(10)         NULL,
    -- Bounding box for quick stop lookup before precise spatial join
    bbox_min_lat        FLOAT               NULL,
    bbox_max_lat        FLOAT               NULL,
    bbox_min_lon        FLOAT               NULL,
    bbox_max_lon        FLOAT               NULL,
    -- WKT polygon (populated from geopandas export)
    polygon_wkt         NVARCHAR(MAX)       NULL,
    -- Phase 4: set to 1 once socioeconomic data joined
    socioeconomic_loaded BIT               NOT NULL DEFAULT 0,
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

-- -----------------------------------------------------------------------------
-- silver.deso_socioeconomic
-- SCB statistics per DeSO area.
-- One row per deso_id per reference_year.
-- Variables match the SCB DeSO dataset (income, education, employment, origin).
-- Source: SCB PxWeb API.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.deso_socioeconomic', 'U') IS NULL
CREATE TABLE silver.deso_socioeconomic (
    deso_socio_sk       INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    deso_id             VARCHAR(20)         NOT NULL,
    reference_year      SMALLINT            NOT NULL,   -- e.g. 2019, 2020
    -- Population
    population_total    INT                 NULL,
    -- Income (median disposable income, SEK)
    median_income_sek   INT                 NULL,
    -- Employment
    employment_rate_pct DECIMAL(5,2)        NULL,
    -- Education (% with post-secondary)
    higher_edu_pct      DECIMAL(5,2)        NULL,
    -- Origin (% born outside Sweden)
    foreign_born_pct    DECIMAL(5,2)        NULL,
    -- Derived income quintile (1=lowest, 5=highest) within Stockholm County
    income_quintile     TINYINT             NULL,
    -- SCB cluster assignment matching Almlöf et al. (2021) methodology
    socio_cluster       TINYINT             NULL,   -- 1-5
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT uq_deso_socio UNIQUE (deso_id, reference_year)
);
GO

-- -----------------------------------------------------------------------------
-- silver.stop_deso_lookup
-- Maps each stop_id to its DeSO area.
-- Populated by spatial join in Phase 4 (stop lat/lon point-in-polygon).
-- Once populated, used as a simple lookup - no spatial queries at query time.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('silver.stop_deso_lookup', 'U') IS NULL
CREATE TABLE silver.stop_deso_lookup (
    stop_id             VARCHAR(50)         NOT NULL PRIMARY KEY,
    deso_id             VARCHAR(20)         NOT NULL,
    match_method        VARCHAR(20)         NOT NULL DEFAULT 'spatial',  -- 'spatial' or 'manual'
    created_at          DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

PRINT 'Silver layer created successfully.';
GO
