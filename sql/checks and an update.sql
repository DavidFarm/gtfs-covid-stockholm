SELECT TOP 50
    stop_id,
    stop_name,
    stop_area_id,
    stop_lat,
    stop_lon
FROM silver.stops
WHERE period_key = 'pre_covid'
  AND location_type = 0  -- actual stops, not parent stations
ORDER BY stop_name;


select top 100 * from silver.stops
where stop_area_id is not null
select top 100 * from bronze.stops
where parent_station is not null
where stop_area_id is not null

SELECT TOP 50
    stop_area_id,
    COUNT(*) AS stop_count,
    MIN(stop_name) AS sample_stop_name
FROM silver.stops
WHERE period_key = 'pre_covid'
  AND stop_area_id IS NOT NULL
GROUP BY stop_area_id
ORDER BY stop_count DESC
--OFFSET 0 ROWS FETCH NEXT 30 ROWS ONLY;

SELECT DISTINCT
    SUBSTRING(stop_id, 5, 4)    AS municipality_code,
    COUNT(*)                     AS stop_count,
    MIN(stop_name)               AS sample_stop
FROM silver.stops
WHERE period_key = 'pre_covid'
  AND location_type = 0
GROUP BY SUBSTRING(stop_id, 5, 4)
ORDER BY stop_count DESC;

SELECT DISTINCT route_type, COUNT(*) as cnt
FROM bronze.routes
WHERE period_key = 'pre_covid'
GROUP BY route_type
ORDER BY cnt DESC;


UPDATE silver.routes
SET transport_mode = CASE
    WHEN route_type BETWEEN 700 AND 799 THEN 'Bus'
    WHEN route_type BETWEEN 100 AND 199 THEN 'Train'
    WHEN route_type BETWEEN 900 AND 999 THEN 'Tram'
    WHEN route_type BETWEEN 400 AND 499 THEN 'Metro'
    WHEN route_type = 1000              THEN 'Ferry'
    ELSE 'Unknown'
END
WHERE transport_mode = 'Unknown';


SELECT
    r.transport_mode,
    ml.income_quintile,
    COUNT(DISTINCT gcc.route_id)            AS routes,
    ROUND(AVG(gcc.pct_change_pre_to_peak),1) AS avg_change,
    SUM(CASE WHEN gcc.change_category = 'major_cut'
             THEN 1 ELSE 0 END)             AS major_cuts
FROM gold.route_covid_comparison gcc
JOIN silver.routes r
    ON  r.route_id   = gcc.route_id
    AND r.period_key = 'pre_covid'
JOIN silver.stop_deso_lookup sdl
    ON  sdl.stop_id IN (
        SELECT TOP 1 stop_id FROM silver.departures
        WHERE route_id = gcc.route_id AND period_key = 'pre_covid'
    )
JOIN silver.deso_areas da  ON da.deso_id          = sdl.deso_id
JOIN silver.municipality_lookup ml ON ml.municipality_code = da.municipality_code
WHERE gcc.pct_change_pre_to_peak IS NOT NULL
GROUP BY r.transport_mode, ml.income_quintile
ORDER BY r.transport_mode, ml.income_quintile DESC;

-- Check what's still Unknown
SELECT transport_mode, COUNT(*) as cnt
FROM silver.routes
WHERE period_key = 'pre_covid'
GROUP BY transport_mode;

SELECT TOP 5 route_type, route_short_name
FROM silver.routes
WHERE period_key = 'pre_covid';

SELECT COLUMN_NAME, DATA_TYPE
FROM StockholmTransit.INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'silver'
  AND TABLE_NAME   = 'routes'
  AND COLUMN_NAME  = 'route_type';
