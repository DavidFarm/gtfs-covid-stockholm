# Stockholm Transit COVID Analysis

## Project purpose
Analyze how SL (Storstockholms Lokaltrafik) restructured its timetable
frequencies before, during, and after COVID-19 — and whether those changes
reflect the socioeconomic geography of Stockholm.

Core question: *"When Stockholm locked down, who did the city keep the buses running for?"*

## Hypothesis
Routes serving lower-income areas (healthcare aides, logistics, retail workers)
maintained higher service frequency during COVID compared to routes serving
higher-income commuter zones. Timetable frequency is used as a proxy for
sustained demand and operational priority.

## Data sources
1. **KoDa API (Trafiklab)** — GTFS static timetables, historical from 2020.
   GTFS Sverige 2 for pre-2020 static snapshots.
   Operator code for SL: `sl`
2. **SCB DeSO** — Socioeconomic area data (income, occupation) joinable to
   Stockholm geography via stop area codes or spatial join.

## Stack
- Python 3.11
- MS SQL Server (local instance), pyodbc
- pandas, geopandas (for spatial joins)
- python-dotenv for secrets
- pytest for validation

## Project phases
- **Phase 1 (current):** Data reconnaissance — validate KoDa data exists and
  is usable for target dates (April 2019, April 2020, April 2021, April 2024).
- **Phase 2:** Schema design + staging load to SQL Server.
- **Phase 3:** Transform — departure frequency by route, time slot, area.
- **Phase 4:** Enrich with SCB DeSO socioeconomic data.
- **Phase 5:** Analytics + visualisation.
- **Phase 6:** ML layer (route clustering by frequency pattern).

## Key conventions
- All secrets via `.env` + `python-dotenv`. Never hardcode keys.
- Raw downloaded files go to `data/raw/` (gitignored).
- SQL DDL scripts live in `sql/schema/`.
- Functions should be small and single-purpose.
- Log meaningfully — every pipeline step should say what it did.
- David's name is always "David Färm" in any documentation output.

## Current task
Validate that KoDa returns usable GTFS static data for SL for the four
target dates. Check file structure, parse stops.txt and stop_times.txt,
confirm departure counts are plausible.
