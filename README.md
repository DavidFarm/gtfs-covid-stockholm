# Stockholm Transit & COVID — A Socioeconomic Analysis

**"When Stockholm locked down, who did the city keep the buses running for?"**

An end-to-end data engineering and analytics project examining how SL
(Storstockholms Lokaltrafik) restructured its timetable frequencies before,
during, and after COVID-19 — and whether those changes reflect the
socioeconomic geography of Stockholm.

---

## The question

Public transit timetables are resource allocation decisions. When demand drops
unevenly across a city, operators face a choice: cut uniformly, or protect
certain routes. This project asks whether Stockholm's transit authority
implicitly protected routes serving lower-income, essential-worker areas during
the pandemic — and whether that pattern is visible in the scheduled data.

---

## Data sources

| Source | Data | Coverage |
|--------|------|----------|
| [KoDa / Trafiklab](https://www.trafiklab.se/api/our-apis/koda/) | GTFS static timetables (SL) | From Feb 2020; GTFS Sverige 2 from 2012 |
| [SCB DeSO](https://www.scb.se/en/services/open-data-api/open-geodata/open-data-for-deso--demographic-statistical-areas/) | Socioeconomic data by area | Income, occupation by demographic zone |

---

## Stack

- **Python 3.11** — ingestion, transformation, analytics
- **MS SQL Server** — local staging and warehouse
- **pandas / geopandas** — data manipulation and spatial joins
- **Power BI** — reporting layer

---

## Project phases

1. **Data reconnaissance** ← *current*
2. Schema design + SQL Server staging
3. Transform — departure frequency by route, time slot, area
4. Enrich with SCB DeSO socioeconomic data
5. Analytics + visualisation
6. ML layer — route clustering by frequency pattern

---

## Setup

```bash
# 1. Clone and create virtual environment
python -m venv .venv
.venv\Scripts\activate        # Windows
# source .venv/bin/activate   # Mac/Linux

# 2. Install dependencies
pip install -r requirements.txt

# 3. Configure secrets
copy .env.template .env       # Windows
# cp .env.template .env       # Mac/Linux
# Then edit .env and add your TRAFIKLAB_KEY

# 4. Run Phase 1 recon
python src/ingest/koda_fetch.py
```

---

## Author

David Färm — Data Engineering student at Nackademin, Stockholm.
