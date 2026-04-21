# src/ingest/koda_fetch.py
"""
Phase 1 — KoDa data reconnaissance.

Downloads GTFS static snapshots from the KoDa API for each analysis date,
extracts key files, and prints a sanity-check summary.

Run from project root:
    python src/ingest/koda_fetch.py
"""

import os
import io
import logging
import requests
# import py7zr
import pandas as pd
from pathlib import Path
from dotenv import load_dotenv
import zipfile

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

# Load .env before importing settings (settings.py reads env for paths)
load_dotenv()

from config.settings import KODA_OPERATOR, ANALYSIS_DATES, DATA_RAW, MORNING_WINDOW_START, MORNING_WINDOW_END

# ── Logging ───────────────────────────────────────────────────────────────────

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger(__name__)

# ── KoDa API ──────────────────────────────────────────────────────────────────

KODA_BASE = "https://api.koda.trafiklab.se/KoDa/api/v2/gtfs-static"


def download_gtfs_static(date: str, operator: str = KODA_OPERATOR) -> Path:
    """
    Download the GTFS static 7z archive for a given date and operator.
    Saves to data/raw/<operator>_<date>.7z.
    Returns the local path. Skips download if file already exists.
    """
    api_key = os.getenv("TRAFIKLAB_KEY")
    if not api_key or api_key == "your_key_here":
        raise EnvironmentError(
            "TRAFIKLAB_KEY not set. Copy .env.template to .env and add your key."
        )

    # dest = DATA_RAW / f"{operator}_{date}.7z"
    dest = DATA_RAW / f"{operator}_{date}.zip"  # was .7z

    if dest.exists():
        log.info(f"Already downloaded: {dest.name} — skipping.")
        return dest

    url = f"{KODA_BASE}/{operator}?date={date}&key={api_key}"
    log.info(f"Downloading {operator} GTFS static for {date} ...")

    response = requests.get(url, timeout=120)
    response.raise_for_status()

    dest.write_bytes(response.content)
    log.info(f"Saved {len(response.content) / 1024:.0f} KB → {dest.name}")
    return dest


def extract_gtfs_files(archive_path: Path, files_wanted: list[str]) -> dict[str, pd.DataFrame]:
    """
    Extract specific files from a GTFS zip archive and return as DataFrames.
    """
    result = {}
    with zipfile.ZipFile(archive_path, mode="r") as archive:
        available = archive.namelist()
        log.info(f"Files in archive: {available}")

        for fname in files_wanted:
            matches = [n for n in available if n.endswith(fname)]
            if not matches:
                log.warning(f"  {fname} not found in archive.")
                continue

            with archive.open(matches[0]) as f:
                df = pd.read_csv(f, dtype=str, low_memory=False)
            result[fname] = df
            log.info(f"  {fname}: {len(df):,} rows, {list(df.columns)}")

    return result

def summarise_departures(stop_times: pd.DataFrame, trips: pd.DataFrame, date: str) -> pd.DataFrame:
    """
    Count departures per hour in the morning window.
    Returns a small summary DataFrame.
    """
    st = stop_times.copy()
    # departure_time can exceed 24:00 in GTFS — parse the hour only
    st["hour"] = st["departure_time"].str[:2].astype(int, errors="ignore")
    window = st[
        (st["hour"] >= MORNING_WINDOW_START) &
        (st["hour"] < MORNING_WINDOW_END)
    ]
    summary = (
        window.groupby("hour")["trip_id"]
        .count()
        .reset_index()
        .rename(columns={"trip_id": "departure_count"})
    )
    summary.insert(0, "date", date)
    return summary


def recon_date(date: str) -> None:
    """Run full recon for one analysis date."""
    log.info(f"\n{'='*60}")
    log.info(f"RECON: {date}")
    log.info(f"{'='*60}")

    try:
        archive = download_gtfs_static(date)
        gtfs = extract_gtfs_files(archive, ["stops.txt", "stop_times.txt", "trips.txt", "routes.txt"])

        if "stop_times.txt" in gtfs and "trips.txt" in gtfs:
            summary = summarise_departures(gtfs["stop_times.txt"], gtfs["trips.txt"], date)
            log.info(f"\nDeparture counts in {MORNING_WINDOW_START}:00–{MORNING_WINDOW_END}:59 window:")
            print(summary.to_string(index=False))

        if "stops.txt" in gtfs:
            stops = gtfs["stops.txt"]
            log.info(f"\nTotal stops in feed: {len(stops):,}")
            log.info(f"Stop columns: {list(stops.columns)}")

    except requests.HTTPError as e:
        log.error(f"HTTP error for {date}: {e}")
    except Exception as e:
        log.error(f"Failed for {date}: {e}", exc_info=True)


# ── Entry point ───────────────────────────────────────────────────────────────

if __name__ == "__main__":
    log.info("Starting Phase 1 data reconnaissance")
    log.info(f"Target dates: {list(ANALYSIS_DATES.values())}")

    for period, date in ANALYSIS_DATES.items():
        recon_date(date)

    log.info("\nReconnaissance complete. Check output above for data quality.")
