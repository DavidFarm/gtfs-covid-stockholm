-- =============================================================================
-- 07_gold_income_enrichment.sql
-- Rebuild gold.route_covid_comparison with income enrichment.
-- Assigns each route a dominant municipality and income profile
-- based on the stops it serves.
--
-- Logic: for each route, find the municipality where the majority
-- of its stops are located → assign that municipality's income profile.
-- =============================================================================

USE StockholmTransit;
GO

-- =============================================================================
-- Step 1: Build a route → municipality mapping
-- For each route, find its dominant municipality (most stops)
-- =============================================================================
IF OBJECT_ID('tempdb..#route_municipality', 'U') IS NOT NULL
    DROP TABLE #route_municipality;

SELECT
    d.route_id,
    da.municipality_code,
    ml.municipality_name,
    ml.median_income_sek,
    ml.income_quintile,
    ml.income_rank,
    ml.area_type,
    COUNT(*) AS stop_count,
    ROW_NUMBER() OVER (
        PARTITION BY d.route_id
        ORDER BY COUNT(*) DESC
    ) AS rn  -- rank municipalities per route by stop count
INTO #route_municipality
FROM silver.departures d
JOIN silver.stops s
    ON  s.stop_id    = d.stop_id
    AND s.period_key = d.period_key
JOIN silver.stop_deso_lookup sdl
    ON  sdl.stop_id  = s.stop_id
JOIN silver.deso_areas da
    ON  da.deso_id   = sdl.deso_id
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = da.municipality_code
WHERE d.period_key = 'pre_covid'   -- use pre-COVID as reference
  AND sdl.deso_id <> 'UNKNOWN'
GROUP BY
    d.route_id,
    da.municipality_code,
    ml.municipality_name,
    ml.median_income_sek,
    ml.income_quintile,
    ml.income_rank,
    ml.area_type;
GO

-- =============================================================================
-- Step 2: Update gold.route_covid_comparison with income data
-- =============================================================================
UPDATE gold.route_covid_comparison
SET
    primary_deso_id      = rm.municipality_code,
    income_quintile_avg  = rm.income_quintile,
    socio_cluster_majority = rm.income_rank
FROM gold.route_covid_comparison gcc
JOIN #route_municipality rm
    ON  rm.route_id = gcc.route_id
    AND rm.rn       = 1;  -- dominant municipality only

PRINT CONCAT('gold.route_covid_comparison enriched: ', @@ROWCOUNT, ' routes updated.');
GO

-- =============================================================================
-- Step 3: Build the key analytical view
-- Routes grouped by income quintile with COVID change statistics
-- =============================================================================
IF OBJECT_ID('gold.income_vs_covid_cuts', 'U') IS NOT NULL
    DROP TABLE gold.income_vs_covid_cuts;

SELECT
    ml.income_quintile,
    ml.municipality_name                            AS dominant_municipality,
    ml.median_income_sek,
    ml.area_type,
    COUNT(DISTINCT gcc.route_id)                    AS total_routes,
    AVG(CAST(gcc.trips_pre_covid  AS FLOAT))        AS avg_trips_pre,
    AVG(CAST(gcc.trips_peak_covid AS FLOAT))        AS avg_trips_peak,
    AVG(gcc.pct_change_pre_to_peak)                 AS avg_pct_change,
    MIN(gcc.pct_change_pre_to_peak)                 AS worst_cut,
    MAX(gcc.pct_change_pre_to_peak)                 AS biggest_increase,
    SUM(CASE WHEN gcc.change_category = 'major_cut' THEN 1 ELSE 0 END)  AS routes_major_cut,
    SUM(CASE WHEN gcc.change_category = 'minor_cut' THEN 1 ELSE 0 END)  AS routes_minor_cut,
    SUM(CASE WHEN gcc.change_category = 'stable'    THEN 1 ELSE 0 END)  AS routes_stable,
    SUM(CASE WHEN gcc.change_category = 'increased' THEN 1 ELSE 0 END)  AS routes_increased
INTO gold.income_vs_covid_cuts
FROM gold.route_covid_comparison gcc
JOIN #route_municipality rm
    ON  rm.route_id = gcc.route_id
    AND rm.rn       = 1
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = rm.municipality_code
WHERE gcc.pct_change_pre_to_peak IS NOT NULL
GROUP BY
    ml.income_quintile,
    ml.municipality_name,
    ml.median_income_sek,
    ml.area_type
ORDER BY ml.income_quintile DESC, avg_pct_change ASC;
GO

-- =============================================================================
-- THE MONEY QUERY — does income predict COVID service cuts?
-- =============================================================================
PRINT '--- Does income predict COVID service changes? ---';

SELECT
    income_quintile,
    COUNT(*)                                            AS municipalities,
    SUM(total_routes)                                   AS total_routes,
    ROUND(AVG(avg_pct_change), 1)                       AS avg_pct_change_pre_to_peak,
    SUM(routes_major_cut)                               AS total_major_cuts,
    SUM(routes_stable)                                  AS total_stable,
    SUM(routes_increased)                               AS total_increased,
    ROUND(
        100.0 * SUM(routes_major_cut) /
        NULLIF(SUM(total_routes), 0), 1
    )                                                   AS pct_routes_cut
FROM gold.income_vs_covid_cuts
GROUP BY income_quintile
ORDER BY income_quintile DESC;
GO

PRINT '--- Top 20 routes by COVID change, with income context ---';

SELECT TOP 20
    gcc.route_short_name,
    gcc.transport_mode,
    rm.municipality_name,
    ml.income_quintile,
    ml.area_type,
    gcc.trips_pre_covid,
    gcc.trips_peak_covid,
    gcc.pct_change_pre_to_peak,
    gcc.change_category
FROM gold.route_covid_comparison gcc
JOIN #route_municipality rm
    ON  rm.route_id = gcc.route_id
    AND rm.rn = 1
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = rm.municipality_code
WHERE gcc.pct_change_pre_to_peak IS NOT NULL
ORDER BY gcc.pct_change_pre_to_peak ASC;


SELECT
    ml.income_quintile,
    ml.municipality_name,
    ml.area_type,
    SUM(CASE WHEN g.period_key = 'pre_covid'  THEN g.total_morning_trips END) AS pre,
    SUM(CASE WHEN g.period_key = 'peak_covid' THEN g.total_morning_trips END) AS peak,
    SUM(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END) AS late,
    SUM(CASE WHEN g.period_key = 'post_covid' THEN g.total_morning_trips END) AS post,
    -- The two comparisons that matter most per your framework
    ROUND(100.0 *
        SUM(CASE WHEN g.period_key = 'post_covid' THEN g.total_morning_trips END) /
        NULLIF(SUM(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END), 0)
        - 100, 1) AS pct_change_pre_to_post,
    ROUND(100.0 *
        SUM(CASE WHEN g.period_key = 'post_covid' THEN g.total_morning_trips END) /
        NULLIF(SUM(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END), 0)
        - 100, 1) AS pct_change_late_to_post
FROM gold.departures_by_route_period g
JOIN silver.routes r
    ON  r.route_id   = g.route_id
    AND r.period_key = g.period_key
JOIN #route_municipality rm
    ON  rm.route_id = g.route_id
    AND rm.rn = 1
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = rm.municipality_code
WHERE r.transport_mode = 'Bus'
GROUP BY ml.income_quintile, ml.municipality_name, ml.area_type
ORDER BY ml.income_quintile DESC, ml.municipality_name;

SELECT
    ml.income_quintile,
    ml.municipality_name,
    ml.area_type,
    SUM(CASE WHEN g.period_key = 'pre_covid'  THEN g.morning_departures END) AS pre,
    SUM(CASE WHEN g.period_key = 'peak_covid' THEN g.morning_departures END) AS peak,
    SUM(CASE WHEN g.period_key = 'late_covid' THEN g.morning_departures END) AS late,
    SUM(CASE WHEN g.period_key = 'post_covid' THEN g.morning_departures END) AS post,
    ROUND(100.0 *
        SUM(CASE WHEN g.period_key = 'post_covid' THEN g.morning_departures END) /
        NULLIF(SUM(CASE WHEN g.period_key = 'pre_covid' THEN g.morning_departures END), 0)
        - 100, 1) AS pct_change_pre_to_post
FROM silver.municipality_lookup ml
LEFT JOIN gold.deso_service_intensity g
    ON g.municipality_code = ml.municipality_code
GROUP BY ml.income_quintile, ml.municipality_name, ml.area_type
ORDER BY ml.income_quintile DESC, pct_change_pre_to_post;


GO
