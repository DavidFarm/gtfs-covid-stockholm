-- =============================================================================
-- 06_municipality_income_lookup.sql
-- Municipality lookup: all 26 Stockholm County municipalities
-- with income profiles and area classification.
--
-- Income data: SCB HE0110 / Stockholm City Statistics Report 2021
-- (reporting year 2019 — last full pre-COVID year)
-- Metric: Median sammanräknad förvärvsinkomst, population 20-64 år
-- Source: https://start.stockholm/globalassets/...inkomster-2019.pdf
--
-- Income quintile ranked within Stockholm County (1=lowest, 5=highest)
-- Income rank: 1 = highest in county
-- =============================================================================

USE StockholmTransit;
GO

IF OBJECT_ID('silver.municipality_lookup', 'U') IS NULL
CREATE TABLE silver.municipality_lookup (
    municipality_code   VARCHAR(10)     NOT NULL PRIMARY KEY,
    municipality_name   VARCHAR(100)    NOT NULL,
    median_income_sek   INT             NOT NULL,
    income_quintile     TINYINT         NOT NULL,   -- 1=lowest, 5=highest
    income_rank         TINYINT         NOT NULL,   -- 1=highest in county
    area_type           VARCHAR(30)     NOT NULL,
    notes               VARCHAR(255)    NULL
);
GO

TRUNCATE TABLE silver.municipality_lookup;
GO

-- =============================================================================
-- All 26 Stockholm County municipalities
-- Codes confirmed via SCB regional divisions
-- Income figures from Stockholm City Statistics 2019 report + SCB HE0110
-- Area types: inner_city, commuter (high-income suburbs), suburban, rural
-- =============================================================================
INSERT INTO silver.municipality_lookup
    (municipality_code, municipality_name, median_income_sek,
     income_quintile, income_rank, area_type, notes)
VALUES
-- ── Quintile 5: Top 20% income ──────────────────────────────────────────────
('0162', 'Danderyd',        455800, 5,  1, 'commuter',   'Highest income in county. Affluent north suburb.'),
('0160', 'Täby',            430800, 5,  2, 'commuter',   'High-income northern commuter town.'),
('0187', 'Vaxholm',         414300, 5,  3, 'commuter',   'Archipelago. High income, low population.'),
('0186', 'Lidingö',         407000, 5,  4, 'commuter',   'Island east of Stockholm. High income.'),
('0184', 'Solna',           405000, 5,  5, 'inner_city', 'Karolinska Hospital, Arenastaden. Dense.'),

-- ── Quintile 4 ───────────────────────────────────────────────────────────────
('0163', 'Sollentuna',      394000, 4,  6, 'commuter',   'Northern suburb. Good rail connection.'),
('0182', 'Nacka',           385000, 4,  7, 'commuter',   'Eastern suburb. Mixed income areas.'),
('0117', 'Österåker',       378000, 4,  8, 'commuter',   'Eastern archipelago commuter.'),
('0183', 'Sundbyberg',      374000, 4,  9, 'inner_city', 'Dense urban, borders Stockholm city.'),
('0115', 'Vallentuna',      370000, 4, 10, 'commuter',   'Northern semi-rural commuter.'),

-- ── Quintile 3: Middle ───────────────────────────────────────────────────────
('0125', 'Ekerö',           366000, 3, 11, 'rural',      'Western island municipality. Mälar islands.'),
('0114', 'Upplands Väsby',  360000, 3, 12, 'commuter',   'Northern commuter. Arlanda proximity.'),
('0120', 'Värmdö',          358000, 3, 13, 'rural',      'Eastern archipelago. Growing commuter.'),
('0123', 'Järfälla',        354000, 3, 14, 'suburban',   'Western suburb. Mixed blue/white collar.'),
('0188', 'Norrtälje',       347000, 3, 15, 'rural',      'Northern rural. Tourism + commuter mix.'),

-- ── Quintile 2 ───────────────────────────────────────────────────────────────
('0191', 'Sigtuna',         343000, 2, 16, 'suburban',   'Airport area. Manufacturing + logistics.'),
('0180', 'Stockholm',       363200, 3, 17, 'inner_city', 'City of Stockholm. Huge internal variation.'),
-- Note: Stockholm is quintile 3 overall but contains both Q1 and Q5 areas internally
('0181', 'Södertälje',      338000, 2, 18, 'suburban',   'Industrial south. AstraZeneca, Scania HQ.'),
('0126', 'Huddinge',        336000, 2, 19, 'suburban',   'Southern suburb. Karolinska Huddinge.'),
('0136', 'Haninge',         334000, 2, 20, 'suburban',   'Southern suburb. Mixed. Handen centre.'),

-- ── Quintile 1: Bottom 20% income ───────────────────────────────────────────
('0139', 'Upplands-Bro',    330000, 1, 21, 'suburban',   'Western suburb. Working class commuter.'),
('0138', 'Tyresö',          328000, 1, 22, 'suburban',   'Southern suburb. Mixed but lower income.'),
('0192', 'Nynäshamn',       324000, 1, 23, 'rural',      'Southern coastal. Ferry to Gotland.'),
('0128', 'Salem',           318000, 1, 24, 'suburban',   'Small southern municipality.'),
('0140', 'Nykvarn',         315000, 1, 25, 'rural',      'Small southern. Rural/industrial mix.'),
('0127', 'Botkyrka',        294500, 1, 26, 'suburban',   'Lowest income in county. Fittja, Alby, Hallunda, Norsborg.');
GO

-- ── Update deso_areas with municipality names ────────────────────────────────
-- Now that we have a proper name lookup, update the placeholder names
UPDATE silver.deso_areas
SET municipality_name = ml.municipality_name
FROM silver.deso_areas da
JOIN silver.municipality_lookup ml
    ON ml.municipality_code = da.municipality_code;
GO

PRINT CONCAT('Municipality lookup loaded. Rows: ',
    CAST((SELECT COUNT(*) FROM silver.municipality_lookup) AS VARCHAR));

PRINT CONCAT('DeSO areas updated with municipality names. Rows updated: ',
    CAST(@@ROWCOUNT AS VARCHAR));
GO

-- ── Sanity check ─────────────────────────────────────────────────────────────
SELECT
    ml.income_rank,
    ml.municipality_name,
    ml.municipality_code,
    ml.median_income_sek,
    ml.income_quintile,
    ml.area_type,
    COUNT(da.deso_id) AS deso_zones
FROM silver.municipality_lookup ml
LEFT JOIN silver.deso_areas da ON da.municipality_code = ml.municipality_code
GROUP BY
    ml.income_rank, ml.municipality_name, ml.municipality_code,
    ml.median_income_sek, ml.income_quintile, ml.area_type
ORDER BY ml.income_rank;
GO
