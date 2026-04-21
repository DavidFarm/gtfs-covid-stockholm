-- =============================================================================
-- DeSO-level service intensity across all four periods
-- Counts morning departures serving each DeSO zone
-- via the stop->DeSO lookup we built in Phase 3a
-- =============================================================================

SELECT
    sdl.deso_id,
    da.municipality_code,
    da.municipality_name,
    d.period_key,
    COUNT(*)                    AS morning_departures
FROM silver.departures d
JOIN silver.stop_deso_lookup sdl
    ON  sdl.stop_id  = d.stop_id
JOIN silver.deso_areas da
    ON  da.deso_id   = sdl.deso_id
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = da.municipality_code
WHERE sdl.deso_id <> 'UNKNOWN'
GROUP BY
    sdl.deso_id,
    da.municipality_code,
    da.municipality_name,
    d.period_key;


-- Save as a permanent gold view
USE StockholmTransit;
GO

IF OBJECT_ID('gold.deso_service_intensity', 'V') IS NOT NULL
    DROP VIEW gold.deso_service_intensity;
GO

CREATE VIEW gold.deso_service_intensity AS
SELECT
    sdl.deso_id,
    da.municipality_code,
    da.municipality_name,
    ml.income_quintile,
    ml.income_rank,
    ml.median_income_sek,
    ml.area_type,
    d.period_key,
    COUNT(*) AS morning_departures
FROM silver.departures d
JOIN silver.stop_deso_lookup sdl
    ON  sdl.stop_id  = d.stop_id
JOIN silver.deso_areas da
    ON  da.deso_id   = sdl.deso_id
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = da.municipality_code
WHERE sdl.deso_id <> 'UNKNOWN'
GROUP BY
    sdl.deso_id,
    da.municipality_code,
    da.municipality_name,
    ml.income_quintile,
    ml.income_rank,
    ml.median_income_sek,
    ml.area_type,
    d.period_key;
GO
