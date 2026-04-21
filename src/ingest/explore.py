# src/ingest/explore.py
"""
Phase 1 exploration — compare departure frequencies across the four snapshots.
Run from project root: python src/ingest/explore.py
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import zipfile
import io
import pandas as pd
from config.settings import ANALYSIS_DATES, DATA_RAW, MORNING_WINDOW_START, MORNING_WINDOW_END, KODA_OPERATOR

def load_gtfs_file(date: str, filename: str) -> pd.DataFrame:
    archive_path = DATA_RAW / f"{KODA_OPERATOR}_{date}.zip"
    with zipfile.ZipFile(archive_path) as z:
        with z.open(filename) as f:
            return pd.read_csv(f, dtype=str, low_memory=False)
        
def check_stop_sequence(date: str):
    stop_times = load_gtfs_file(date, "stop_times.txt")
    print(f"\n{date} — stop_sequence sample values:")
    print(stop_times["stop_sequence"].value_counts().head(10))

def get_morning_departures(date: str) -> pd.DataFrame:
    """
    Returns one row per trip in the morning window, with route info attached.
    """
    stop_times = load_gtfs_file(date, "stop_times.txt")
    trips      = load_gtfs_file(date, "trips.txt")
    routes     = load_gtfs_file(date, "routes.txt")

    # Parse hour from departure_time (GTFS can exceed 24:xx, that's fine)
    stop_times["hour"] = stop_times["departure_time"].str[:2].astype(int, errors="ignore")

    # Keep only morning window, and only the first stop of each trip (stop_sequence == 1)
    # This avoids counting the same trip multiple times (once per stop)
    morning = stop_times[
        (stop_times["hour"] >= MORNING_WINDOW_START) &
        (stop_times["hour"] < MORNING_WINDOW_END) &
        (stop_times["stop_sequence"] == "1")
    ]

    # Join route info
    merged = morning.merge(trips[["trip_id", "route_id"]], on="trip_id", how="left")
    merged = merged.merge(routes[["route_id", "route_short_name", "route_long_name"]], on="route_id", how="left")
    merged["period"] = date

    return merged[["period", "route_id", "route_short_name", "route_long_name", "trip_id", "hour"]]


def main():
    all_periods = []

    for period, date in ANALYSIS_DATES.items():
        print(f"\nLoading {period} ({date}) ...")
        df = get_morning_departures(date)
        print(f"  Morning trips found: {len(df):,}")
        all_periods.append(df)

    combined = pd.concat(all_periods, ignore_index=True)

    # ── Summary 1: Total morning trips per period ─────────────────────────────
    print("\n\n=== Total morning trips per period (06:00-09:59) ===")
    summary = combined.groupby("period")["trip_id"].count().reset_index()
    summary.columns = ["period", "trip_count"]
    print(summary.to_string(index=False))

    # ── Summary 2: Trips per route, pivoted across periods ───────────────────
    print("\n\n=== Morning trips per route, by period ===")
    pivot = (
        combined.groupby(["route_short_name", "period"])["trip_id"]
        .count()
        .unstack(fill_value=0)
        .reset_index()
    )
    # Add a column showing % change from pre_covid to peak_covid
    pre  = ANALYSIS_DATES["pre_covid"]
    peak = ANALYSIS_DATES["peak_covid"]
    if pre in pivot.columns and peak in pivot.columns:
        pivot["pct_change_pre_to_peak"] = (
            (pivot[peak] - pivot[pre]) / pivot[pre].replace(0, pd.NA) * 100
        ).round(1)
        pivot = pivot.sort_values("pct_change_pre_to_peak")

    pd.set_option("display.max_rows", 100)
    pd.set_option("display.width", 120)
    print(pivot.to_string(index=False))

# ── Summary 3: Biggest cuts and biggest holds ─────────────────────────────
    if "pct_change_pre_to_peak" in pivot.columns:
        pivot["pct_change_pre_to_peak"] = pd.to_numeric(pivot["pct_change_pre_to_peak"], errors="coerce")

        print("\n\n=== Top 10 routes with BIGGEST cuts (pre → peak COVID) ===")
        print(pivot.nsmallest(10, "pct_change_pre_to_peak")[
            ["route_short_name", pre, peak, "pct_change_pre_to_peak"]
        ].to_string(index=False))

        print("\n\n=== Top 10 routes with SMALLEST cuts / held steady ===")
        print(pivot.nlargest(10, "pct_change_pre_to_peak")[
            ["route_short_name", pre, peak, "pct_change_pre_to_peak"]
        ].to_string(index=False))

if __name__ == "__main__":
    
    for period, date in ANALYSIS_DATES.items():
        check_stop_sequence(date)

    main()