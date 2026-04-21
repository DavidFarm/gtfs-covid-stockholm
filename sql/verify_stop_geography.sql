-- =============================================================================
-- verify_stop_geography.sql
-- Run in SSMS after load_stop_geography.py to check results.
-- =============================================================================

USE StockholmTransit;
GO

-- How many stops mapped per municipality?
SELECT
    da.municipality_name,
    da.deso_id          AS municipality_code,
    COUNT(*)            AS stops_mapped
FROM silver.stop_deso_lookup sdl
JOIN silver.deso_areas da ON da.deso_id = sdl.deso_id
GROUP BY da.municipality_name, da.deso_id
ORDER BY stops_mapped DESC;
GO

-- How many stops went unmatched?
SELECT
    match_method,
    COUNT(*) AS stop_count
FROM silver.stop_deso_lookup
GROUP BY match_method;
GO

-- Spot check: what municipality did Rinkeby get?
SELECT
    s.stop_name,
    s.stop_lat,
    s.stop_lon,
    sdl.deso_id,
    da.municipality_name
FROM silver.stops s
JOIN silver.stop_deso_lookup sdl ON sdl.stop_id = s.stop_id
JOIN silver.deso_areas da        ON da.deso_id  = sdl.deso_id
WHERE s.stop_name LIKE '%Rinkeby%'
  AND s.period_key = 'pre_covid'
ORDER BY s.stop_name;
GO

-- Spot check: Danderyd
SELECT
    s.stop_name,
    sdl.deso_id,
    da.municipality_name
FROM silver.stops s
JOIN silver.stop_deso_lookup sdl ON sdl.stop_id = s.stop_id
JOIN silver.deso_areas da        ON da.deso_id  = sdl.deso_id
WHERE s.stop_name LIKE '%Danderyd%'
  AND s.period_key = 'pre_covid'
ORDER BY s.stop_name;
GO
