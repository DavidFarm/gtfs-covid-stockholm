# gtfs-covid-stockholm

An end-to-end data engineering project analysing how Stockholm's public bus network changed across four snapshots spanning a global pandemic — from the last normal week before COVID restrictions (March 2020) to the post-pandemic new normal (April 2024).

---

## The question

When a city goes through a crisis, who does its public infrastructure keep serving?

Stockholm's transit authority SL adjusts timetables in response to demand. Timetable frequency is therefore an indirect but measurable proxy for sustained ridership. This project uses four years of GTFS timetable data to ask: did service levels change differently across Stockholm County's 26 municipalities, and does that pattern correlate with the socioeconomic profile of those areas?

The hypothesis going in was that lower-income areas, where residents are more likely to work in roles that cannot be done remotely, would see service maintained or increased during COVID, while higher-income commuter suburbs might see reductions as office workers stayed home. The data partially confirms this, partially surprises, and raises questions the existing literature has not yet addressed.

---

## Tech stack

| Layer | Technologies |
|---|---|
| Data ingestion | Python, requests, zipfile, Trafiklab KoDa API, SCB PxWeb API |
| Data storage | Microsoft SQL Server (local), pyodbc |
| Pipeline architecture | Bronze / Silver / Gold (Medallion architecture) |
| Transformation | T-SQL, pandas |
| Geospatial | geopandas, shapely, SWEREF99TM → WGS84 reprojection, point-in-polygon spatial join |
| Visualisation | matplotlib, folium (interactive choropleth) |
| Data modelling | Dimensional modelling, SCD-aware staging, incremental load patterns |
| Environment | Python 3.11, VS Code, virtual environment, python-dotenv |

---

## Architecture

```
Trafiklab KoDa API          SCB PxWeb API         SCB DeSO GeoPackage
(GTFS static snapshots)     (demographics)        (municipality polygons)
        |                         |                        |
        v                         v                        v
  Bronze layer               municipality_lookup      spatial join
  (raw GTFS tables,          (income quintile,        (stop → DeSO zone
   4 periods × 5 files)       foreign-born %)         via geopandas sjoin)
        |                         |                        |
        +-------------------------+------------------------+
                                  |
                            Silver layer
                      (typed, cleaned, joined:
                       routes, stops, departures,
                       stop_deso_lookup, deso_areas)
                                  |
                            Gold layer
                      (analytical aggregates:
                       departures by route/period,
                       COVID comparison, DeSO intensity,
                       income vs service change)
                                  |
                    +-------------+-------------+
                    |                           |
             Static map (PNG)         Interactive map (HTML)
             GitHub README            folium choropleth
                                      with hover tooltips
```

---

## Data sources

**Trafiklab KoDa** — historical GTFS static timetable snapshots for SL (Storstockholms Lokaltrafik), accessed via the KoDa API. Coverage from February 2020 onwards. Four snapshots were selected:

| Period | Date | Rationale |
|---|---|---|
| Pre-COVID | 2020-03-09 | Last normal working week before Swedish restrictions |
| Peak COVID | 2020-04-08 | Acute pandemic period, spring timetable in effect |
| Late COVID | 2021-04-07 | Swedish normalisation underway, restrictions still active |
| Post-COVID | 2024-04-17 | New normal, four years on |

Date selection required care. An initial post-COVID date (2020-04-10) was rejected after identifying that it fell during Stockholm's school Easter holiday (påsklov, week 15), which would have introduced a systematic downward bias in outer suburban routes. Similarly, the first pre-COVID candidate (2020-03-01) fell during sportlov. Both were replaced after data quality checks.

**SCB (Statistics Sweden)** — two datasets:

- *PxWeb API (BE0101E/InrUtrFoddaRegAlKon):* Population by birth region per municipality, reference year 2020. Used to calculate foreign-born percentage as a socioeconomic indicator.
- *DeSO GeoPackage:* Demographic Statistical Area polygon boundaries (SWEREF99TM projection), covering 6,160 zones nationally, filtered to 1,362 zones in Stockholm County for the spatial join.

---

## Pipeline detail

**Bronze layer** ingests raw GTFS files (routes.txt, trips.txt, stop_times.txt, stops.txt, calendar_dates.txt) directly from the downloaded zip archives into SQL Server with minimal transformation. All columns are stored as VARCHAR to preserve raw data integrity. A load_log table tracks every file load for traceability.

**Silver layer** applies typed transformations: route_type cast to SMALLINT (required because GTFS uses extended type codes above TINYINT range, a bug caught during development), lat/lon cast to FLOAT, departure hours parsed as integers. The spatial join runs in Python using geopandas: 13,851 stop points are matched against 1,362 DeSO polygons via point-in-polygon, achieving a 98.4% match rate (the unmatched 1.6% are stops outside Stockholm County on UL routes). Results are persisted to silver.stop_deso_lookup, enabling subsequent SQL queries to use a simple lookup join without any geometry in the database.

**Gold layer** holds pre-aggregated analytical tables: morning departure counts by route and period, pre/post percentage changes, route-to-municipality assignments (by dominant stop geography), and DeSO-level service intensity. These are the tables Power BI or any reporting tool would connect to.

---

## Findings

**During the acute COVID period (March → April 2020), SL held the network.** Across 555 routes, only 22 (4%) saw cuts exceeding 10%. This aligns with the findings of Jenelius & Cebecauer (2020) and Almlöf et al. (2021) at KTH, who established using smart card validation data that ridership fell 60% in Stockholm while supply remained largely unchanged. This project arrives at the same conclusion from the supply side using timetable data — a methodologically independent validation.

Bus routes serving the lowest-income municipalities averaged a 32% service increase during peak COVID compared to 13% for the highest-income areas. This is consistent with Almlöf et al.'s finding that lower-income, transit-dependent residents continued travelling throughout the pandemic. SL's timetable decisions appear to have followed sustained demand signals rather than geographic or socioeconomic preferences.

**The post-COVID recovery (2021 → 2024) is more varied.** The outer archipelago and rural commuter belt — Norrtälje (-29%), Värmdö (-24%), Österåker (-17%), Nacka (-15%) — saw meaningful declines relative to the pre-COVID baseline. These are municipalities where long-distance commuting was the primary transit use case, and remote work normalisation plausibly reduced structural demand permanently.

Several inner and mid-ring municipalities grew: Lidingö (+27%), Järfälla (+18%), Södertälje (+18%), Huddinge (+13%). In Lidingö's case, some of this increase reflects temporary bus substitution during Lidingöbanan tram infrastructure works (documented in SL's 2023 timetable announcements) rather than genuine service growth. Danderyd (+4%) reflects documented investment in the Danderyds sjukhus hospital corridor.

**The Botkyrka arc.** Botkyrka — the lowest-income municipality in Stockholm County, with 43% foreign-born population — shows a pattern worth noting: 1,076 pre-COVID → 1,422 at peak → 1,428 late COVID → 1,022 post-COVID. Service expanded substantially during the crisis and held through 2021, then fell back near the original baseline by 2024. Whether this reflects normalised demand, resource reallocation, or something else is a question the timetable data cannot answer alone.

---

## Map

The static map below shows pre-COVID to post-COVID service change by municipality. The interactive version (outputs/map_service_change.html) includes hover tooltips with income quintile, median income, foreign-born percentage, and service figures for all four periods.

![Stockholm County bus service change: pre-COVID to post-COVID](outputs/map_service_change.png)

---

## Limitations

Timetable frequency is a proxy for service provision, not ridership. A scheduled departure that ran empty still counts. Conversely, overcrowded buses running at full frequency are indistinguishable from the same frequency running at low occupancy.

The four snapshots represent single weekdays in April or March of their respective years. Spring timetables are in effect for all periods, which controls for seasonal variation but means the dataset does not capture within-year fluctuation.

Municipality-level aggregation obscures within-Stockholm variation. Stockholm city (0180) contains 569 DeSO zones spanning some of the wealthiest and poorest neighbourhoods in the county. The DeSO-level service intensity view in the gold layer preserves this granularity for further analysis.

---

## References

Jenelius, E. & Cebecauer, M. (2020). *Impacts of COVID-19 on public transport ridership in Sweden: Analysis of ticket validations, sales and passenger counts.* Transportation Research Interdisciplinary Perspectives, 8, 100242.

Almlöf, E., Rubensson, I., Cebecauer, M. & Jenelius, E. (2021). *Who continued travelling by public transport during COVID-19? Socioeconomic factors explaining travel behaviour in Stockholm 2020 based on smart card data.* European Transport Research Review, 13, 31.

---

## Project notes

This is an investigatory research project. The code reflects an iterative analytical process and is published for reference and review. Data files are not included due to size; the pipeline can be pointed at fresh KoDa and SCB downloads by following the configuration in `config/settings.py` and `.env.template`.

This project was developed with AI assistance (Claude, Anthropic) for code generation, research, and analysis.

---

*David Färm — Data Engineering student, Nackademin Stockholm*
*[LinkedIn](https://www.linkedin.com/in/david-färm-a16022294) · [GitHub](https://github.com/DavidFarm)*