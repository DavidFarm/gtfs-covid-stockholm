SELECT
    income_rank,
    municipality_name,
    income_quintile,
    median_income_sek,
    foreign_born_pct,
    area_type
FROM silver.municipality_lookup
ORDER BY foreign_born_pct DESC;

