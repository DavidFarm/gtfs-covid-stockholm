ALTER TABLE silver.routes
ALTER COLUMN route_type SMALLINT NULL;

UPDATE sr
SET route_type = TRY_CAST(br.route_type AS SMALLINT)
FROM silver.routes sr
JOIN bronze.routes br
    ON  br.period_key = sr.period_key
    AND br.route_id   = sr.route_id;

    UPDATE silver.routes
SET transport_mode = CASE
    WHEN route_type BETWEEN 700 AND 799 THEN 'Bus'
    WHEN route_type BETWEEN 100 AND 199 THEN 'Train'
    WHEN route_type BETWEEN 900 AND 999 THEN 'Tram'
    WHEN route_type BETWEEN 400 AND 499 THEN 'Metro'
    WHEN route_type = 1000              THEN 'Ferry'
    ELSE 'Unknown'
END;

SELECT transport_mode, COUNT(*) AS cnt
FROM silver.routes
WHERE period_key = 'pre_covid'
GROUP BY transport_mode;


SELECT
    r.transport_mode,
    ml.income_quintile,
    COUNT(DISTINCT gcc.route_id)             AS routes,
    ROUND(AVG(gcc.pct_change_pre_to_peak),1) AS avg_change,
    SUM(CASE WHEN gcc.change_category = 'major_cut'
             THEN 1 ELSE 0 END)              AS major_cuts
FROM gold.route_covid_comparison gcc
JOIN silver.routes r
    ON  r.route_id   = gcc.route_id
    AND r.period_key = 'pre_covid'
JOIN #route_municipality rm
    ON  rm.route_id = gcc.route_id
    AND rm.rn = 1
JOIN silver.municipality_lookup ml
    ON  ml.municipality_code = rm.municipality_code
WHERE gcc.pct_change_pre_to_peak IS NOT NULL
GROUP BY r.transport_mode, ml.income_quintile
ORDER BY r.transport_mode, ml.income_quintile DESC;

SELECT
    g.route_short_name,
    g.route_long_name,
    MAX(CASE WHEN g.period_key = 'pre_covid'  THEN g.total_morning_trips END) AS pre,
    MAX(CASE WHEN g.period_key = 'peak_covid' THEN g.total_morning_trips END) AS peak,
    MAX(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END) AS late,
    MAX(CASE WHEN g.period_key = 'post_covid' THEN g.total_morning_trips END) AS post
FROM gold.departures_by_route_period g
JOIN silver.routes r
    ON  r.route_id   = g.route_id
    AND r.period_key = g.period_key
WHERE r.transport_mode = 'Ferry'
GROUP BY g.route_short_name, g.route_long_name
ORDER BY g.route_short_name;


SELECT
    route_id,
    route_short_name,
    route_long_name,
    route_type,
    transport_mode,
    period_key
FROM silver.routes
WHERE transport_mode = 'Ferry'
ORDER BY route_short_name;


SELECT
    r.route_short_name,
    r.route_long_name,
    MAX(CASE WHEN g.period_key = 'pre_covid'  THEN g.total_morning_trips END) AS pre_mar2020,
    MAX(CASE WHEN g.period_key = 'peak_covid' THEN g.total_morning_trips END) AS peak_apr2020,
    MAX(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END) AS late_apr2021,
    MAX(CASE WHEN g.period_key = 'post_covid' THEN g.total_morning_trips END) AS post_apr2024,
    -- Key ratios
    ROUND(100.0 * MAX(CASE WHEN g.period_key = 'peak_covid' THEN g.total_morning_trips END) /
        NULLIF(MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END), 0) - 100, 1)
        AS pct_change_pre_to_peak,
    ROUND(100.0 * MAX(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END) /
        NULLIF(MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END), 0) - 100, 1)
        AS pct_change_pre_to_late
FROM gold.departures_by_route_period g
JOIN silver.routes r
    ON  r.route_id   = g.route_id
    AND r.period_key = 'pre_covid'
WHERE r.transport_mode = 'Ferry'
  AND MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END) > 0
GROUP BY r.route_short_name, r.route_long_name
HAVING MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END) > 0
ORDER BY pct_change_pre_to_peak DESC;

SELECT
    r.route_short_name,
    r.route_long_name,
    MAX(CASE WHEN g.period_key = 'pre_covid'  THEN g.total_morning_trips END) AS pre_mar2020,
    MAX(CASE WHEN g.period_key = 'peak_covid' THEN g.total_morning_trips END) AS peak_apr2020,
    MAX(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END) AS late_apr2021,
    MAX(CASE WHEN g.period_key = 'post_covid' THEN g.total_morning_trips END) AS post_apr2024,
    ROUND(100.0 * MAX(CASE WHEN g.period_key = 'peak_covid' THEN g.total_morning_trips END) /
        NULLIF(MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END), 0) - 100, 1)
        AS pct_change_pre_to_peak,
    ROUND(100.0 * MAX(CASE WHEN g.period_key = 'late_covid' THEN g.total_morning_trips END) /
        NULLIF(MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END), 0) - 100, 1)
        AS pct_change_pre_to_late
FROM gold.departures_by_route_period g
JOIN silver.routes r
    ON  r.route_id   = g.route_id
    AND r.period_key = 'pre_covid'
WHERE r.transport_mode = 'Ferry'
GROUP BY r.route_short_name, r.route_long_name
HAVING MAX(CASE WHEN g.period_key = 'pre_covid' THEN g.total_morning_trips END) > 0
ORDER BY pct_change_pre_to_peak DESC;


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




