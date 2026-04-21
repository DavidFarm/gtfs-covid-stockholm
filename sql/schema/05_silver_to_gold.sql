-- =============================================================================
-- 05_silver_to_gold.sql
-- Build analytical gold tables from silver.
-- Safe to re-run: truncates gold tables before reloading.
-- =============================================================================

USE StockholmTransit;
GO

-- -----------------------------------------------------------------------------
-- gold.departures_by_route_period
-- -----------------------------------------------------------------------------
TRUNCATE TABLE gold.departures_by_route_period;

INSERT INTO gold.departures_by_route_period (
    period_key, period_label, sort_order, snapshot_date,
    route_id, route_short_name, route_long_name, transport_mode,
    total_morning_trips,
    trips_hour_06, trips_hour_07, trips_hour_08, trips_hour_09
)
SELECT
    p.period_key,
    p.period_label,
    p.sort_order,
    p.snapshot_date,
    r.route_id,
    r.route_short_name,
    r.route_long_name,
    r.transport_mode,
    COUNT(*)                                                        AS total_morning_trips,
    SUM(CASE WHEN d.departure_hour = 6 THEN 1 ELSE 0 END)         AS trips_hour_06,
    SUM(CASE WHEN d.departure_hour = 7 THEN 1 ELSE 0 END)         AS trips_hour_07,
    SUM(CASE WHEN d.departure_hour = 8 THEN 1 ELSE 0 END)         AS trips_hour_08,
    SUM(CASE WHEN d.departure_hour = 9 THEN 1 ELSE 0 END)         AS trips_hour_09
FROM silver.departures d
INNER JOIN silver.routes r
    ON  r.period_key = d.period_key
    AND r.route_id   = d.route_id
INNER JOIN silver.dim_period p
    ON  p.period_key = d.period_key
GROUP BY
    p.period_key, p.period_label, p.sort_order, p.snapshot_date,
    r.route_id, r.route_short_name, r.route_long_name, r.transport_mode;

PRINT CONCAT('gold.departures_by_route_period loaded: ', @@ROWCOUNT, ' rows');
GO

-- -----------------------------------------------------------------------------
-- gold.route_covid_comparison  — pivot all four periods onto one row per route
-- -----------------------------------------------------------------------------
TRUNCATE TABLE gold.route_covid_comparison;

WITH pivoted AS (
    SELECT
        route_id,
        MAX(route_short_name)                                       AS route_short_name,
        MAX(route_long_name)                                        AS route_long_name,
        MAX(transport_mode)                                         AS transport_mode,
        SUM(CASE WHEN period_key = 'pre_covid'  THEN total_morning_trips END) AS trips_pre,
        SUM(CASE WHEN period_key = 'peak_covid' THEN total_morning_trips END) AS trips_peak,
        SUM(CASE WHEN period_key = 'late_covid' THEN total_morning_trips END) AS trips_late,
        SUM(CASE WHEN period_key = 'post_covid' THEN total_morning_trips END) AS trips_post
    FROM gold.departures_by_route_period
    GROUP BY route_id
)
INSERT INTO gold.route_covid_comparison (
    route_id, route_short_name, route_long_name, transport_mode,
    trips_pre_covid, trips_peak_covid, trips_late_covid, trips_post_covid,
    pct_change_pre_to_peak, pct_change_peak_to_late,
    pct_change_late_to_post, pct_change_pre_to_post,
    change_category
)
SELECT
    route_id,
    route_short_name,
    route_long_name,
    transport_mode,
    trips_pre,
    trips_peak,
    trips_late,
    trips_post,
    -- Percentage changes (NULL if denominator is 0)
    CASE WHEN ISNULL(trips_pre,  0) = 0 THEN NULL
         ELSE ROUND(100.0 * (trips_peak - trips_pre)  / trips_pre,  1) END,
    CASE WHEN ISNULL(trips_peak, 0) = 0 THEN NULL
         ELSE ROUND(100.0 * (trips_late - trips_peak) / trips_peak, 1) END,
    CASE WHEN ISNULL(trips_late, 0) = 0 THEN NULL
         ELSE ROUND(100.0 * (trips_post - trips_late) / trips_late, 1) END,
    CASE WHEN ISNULL(trips_pre,  0) = 0 THEN NULL
         ELSE ROUND(100.0 * (trips_post - trips_pre)  / trips_pre,  1) END,
    -- Change category based on pre→peak change
    CASE
        WHEN trips_pre = 0 OR trips_pre IS NULL THEN 'new_route'
        WHEN 100.0 * (trips_peak - trips_pre) / trips_pre <= -25 THEN 'major_cut'
        WHEN 100.0 * (trips_peak - trips_pre) / trips_pre <= -10 THEN 'minor_cut'
        WHEN 100.0 * (trips_peak - trips_pre) / trips_pre <=  10 THEN 'stable'
        ELSE 'increased'
    END
FROM pivoted;

PRINT CONCAT('gold.route_covid_comparison loaded: ', @@ROWCOUNT, ' rows');
GO

-- -----------------------------------------------------------------------------
-- gold.network_summary — one row per period
-- -----------------------------------------------------------------------------
TRUNCATE TABLE gold.network_summary;

INSERT INTO gold.network_summary (
    period_key, period_label, sort_order, snapshot_date,
    total_routes, total_morning_trips,
    routes_with_cuts, routes_stable, routes_increased,
    avg_trips_per_route
)
SELECT
    g.period_key,
    g.period_label,
    g.sort_order,
    g.snapshot_date,
    COUNT(DISTINCT g.route_id)              AS total_routes,
    SUM(g.total_morning_trips)              AS total_morning_trips,
    SUM(CASE WHEN c.pct_change_pre_to_peak < -10  THEN 1 ELSE 0 END) AS routes_with_cuts,
    SUM(CASE WHEN c.pct_change_pre_to_peak BETWEEN -10 AND 10
             OR  c.pct_change_pre_to_peak IS NULL THEN 1 ELSE 0 END) AS routes_stable,
    SUM(CASE WHEN c.pct_change_pre_to_peak > 10   THEN 1 ELSE 0 END) AS routes_increased,
    ROUND(AVG(CAST(g.total_morning_trips AS FLOAT)), 2)
FROM gold.departures_by_route_period g
LEFT JOIN gold.route_covid_comparison c ON c.route_id = g.route_id
GROUP BY g.period_key, g.period_label, g.sort_order, g.snapshot_date;

PRINT CONCAT('gold.network_summary loaded: ', @@ROWCOUNT, ' rows');
GO

-- =============================================================================
-- Quick sanity check queries — run after load to verify
-- =============================================================================

PRINT '--- Sanity check: network summary ---';
SELECT period_label, total_routes, total_morning_trips,
       routes_with_cuts, routes_stable, routes_increased
FROM gold.network_summary
ORDER BY sort_order;

PRINT '--- Sanity check: top 10 cut routes ---';
SELECT TOP 10
    route_short_name,
    trips_pre_covid, trips_peak_covid,
    pct_change_pre_to_peak,
    change_category
FROM gold.route_covid_comparison
WHERE pct_change_pre_to_peak IS NOT NULL
ORDER BY pct_change_pre_to_peak ASC;
GO
