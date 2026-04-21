-- =============================================================================
-- GOLD LAYER — Analytical aggregates ready for Power BI / reporting
-- Pre-aggregated for performance. Rebuilt fully on each pipeline run.
-- These are the tables you connect Power BI to.
-- =============================================================================

USE StockholmTransit;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'gold')
    EXEC('CREATE SCHEMA gold');
GO

-- -----------------------------------------------------------------------------
-- gold.departures_by_route_period
-- Core analytical table. One row per route per period.
-- Total morning departures + breakdown by hour.
-- This is the primary table for the COVID comparison story.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('gold.departures_by_route_period', 'U') IS NULL
CREATE TABLE gold.departures_by_route_period (
    route_period_sk         INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    -- Dimensions
    period_key              VARCHAR(20)         NOT NULL,
    period_label            VARCHAR(50)         NOT NULL,
    sort_order              TINYINT             NOT NULL,
    snapshot_date           DATE                NOT NULL,
    route_id                VARCHAR(50)         NOT NULL,
    route_short_name        VARCHAR(50)         NULL,
    route_long_name         VARCHAR(255)        NULL,
    transport_mode          VARCHAR(20)         NULL,
    -- Morning window totals (06:00-09:59)
    total_morning_trips     INT                 NOT NULL DEFAULT 0,
    trips_hour_06           INT                 NOT NULL DEFAULT 0,
    trips_hour_07           INT                 NOT NULL DEFAULT 0,
    trips_hour_08           INT                 NOT NULL DEFAULT 0,
    trips_hour_09           INT                 NOT NULL DEFAULT 0,
    -- ETL
    refreshed_at            DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

CREATE INDEX ix_gold_route_period
    ON gold.departures_by_route_period (route_short_name, period_key);
GO

-- -----------------------------------------------------------------------------
-- gold.route_covid_comparison
-- One row per route with all four periods side by side.
-- Pre-calculates percentage changes for direct use in Power BI visuals.
-- This is the "money table" for the project narrative.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('gold.route_covid_comparison', 'U') IS NULL
CREATE TABLE gold.route_covid_comparison (
    route_sk                INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    route_id                VARCHAR(50)         NOT NULL,
    route_short_name        VARCHAR(50)         NULL,
    route_long_name         VARCHAR(255)        NULL,
    transport_mode          VARCHAR(20)         NULL,
    -- Trip counts per period
    trips_pre_covid         INT                 NULL,
    trips_peak_covid        INT                 NULL,
    trips_late_covid        INT                 NULL,
    trips_post_covid        INT                 NULL,
    -- Period-over-period changes
    pct_change_pre_to_peak  DECIMAL(8,2)        NULL,   -- The key COVID cut metric
    pct_change_peak_to_late DECIMAL(8,2)        NULL,
    pct_change_late_to_post DECIMAL(8,2)        NULL,
    pct_change_pre_to_post  DECIMAL(8,2)        NULL,   -- Net long-run change
    -- Classification (populated by Python analytics script)
    change_category         VARCHAR(30)         NULL,   -- 'major_cut','minor_cut','stable','increased'
    -- DeSO enrichment (NULL until Phase 4)
    primary_deso_id         VARCHAR(20)         NULL,
    income_quintile_avg     DECIMAL(4,2)        NULL,   -- avg of served areas
    socio_cluster_majority  TINYINT             NULL,
    -- ETL
    refreshed_at            DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

-- -----------------------------------------------------------------------------
-- gold.network_summary
-- One row per period. Network-level KPIs for the executive summary visual.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('gold.network_summary', 'U') IS NULL
CREATE TABLE gold.network_summary (
    summary_sk              INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key              VARCHAR(20)         NOT NULL UNIQUE,
    period_label            VARCHAR(50)         NOT NULL,
    sort_order              TINYINT             NOT NULL,
    snapshot_date           DATE                NOT NULL,
    -- Counts
    total_routes            INT                 NOT NULL DEFAULT 0,
    total_morning_trips     INT                 NOT NULL DEFAULT 0,
    routes_with_cuts        INT                 NOT NULL DEFAULT 0,   -- pct_change < -10%
    routes_stable           INT                 NOT NULL DEFAULT 0,   -- -10% to +10%
    routes_increased        INT                 NOT NULL DEFAULT 0,   -- > +10%
    -- Averages
    avg_trips_per_route     DECIMAL(8,2)        NULL,
    median_pct_change       DECIMAL(8,2)        NULL,
    -- ETL
    refreshed_at            DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME()
);
GO

-- =============================================================================
-- GOLD DeSO PLACEHOLDER — populated in Phase 4
-- =============================================================================

-- -----------------------------------------------------------------------------
-- gold.departures_by_deso_period
-- Once DeSO enrichment is complete: departures aggregated by socioeconomic area.
-- The key table for the "did cuts follow socioeconomic geography?" question.
-- -----------------------------------------------------------------------------
IF OBJECT_ID('gold.departures_by_deso_period', 'U') IS NULL
CREATE TABLE gold.departures_by_deso_period (
    deso_period_sk          INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    period_key              VARCHAR(20)         NOT NULL,
    period_label            VARCHAR(50)         NOT NULL,
    snapshot_date           DATE                NOT NULL,
    -- DeSO area
    deso_id                 VARCHAR(20)         NOT NULL,
    deso_name               VARCHAR(255)        NULL,
    municipality_name       VARCHAR(100)        NULL,
    -- Socioeconomic profile
    income_quintile         TINYINT             NULL,
    socio_cluster           TINYINT             NULL,
    -- Departures serving this area (routes whose stops fall in this DeSO zone)
    total_morning_trips     INT                 NOT NULL DEFAULT 0,
    distinct_routes         INT                 NOT NULL DEFAULT 0,
    -- ETL
    refreshed_at            DATETIME2           NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT uq_gold_deso_period UNIQUE (deso_id, period_key)
);
GO

PRINT 'Gold layer created successfully.';
GO
