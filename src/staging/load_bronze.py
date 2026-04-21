# src/staging/load_bronze.py
"""
Phase 2 — Load raw GTFS data into the Bronze layer of SQL Server.

Reads the four downloaded zip files and bulk-inserts into bronze schema tables.
Logs each load to bronze.load_log for traceability.

Run from project root:
    python src/staging/load_bronze.py
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import os
import zipfile
import io
import logging
import pyodbc
import pandas as pd
from dotenv import load_dotenv
from config.settings import ANALYSIS_DATES, DATA_RAW, KODA_OPERATOR

load_dotenv()

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger(__name__)

# GTFS files we want to load (others like shapes.txt are skipped)
GTFS_FILES = [
    "routes.txt",
    "trips.txt",
    "stop_times.txt",
    "stops.txt",
    "calendar_dates.txt",
]

# Column maps: GTFS file -> bronze table columns (excluding ETL metadata)
COLUMN_MAPS = {
    "routes.txt": [
        "route_id", "agency_id", "route_short_name",
        "route_long_name", "route_type", "route_color", "route_text_color"
    ],
    "trips.txt": [
        "route_id", "service_id", "trip_id",
        "trip_headsign", "direction_id", "shape_id"
    ],
    "stop_times.txt": [
        "trip_id", "arrival_time", "departure_time",
        "stop_id", "stop_sequence", "pickup_type", "drop_off_type"
    ],
    "stops.txt": [
        "stop_id", "stop_name", "stop_lat", "stop_lon",
        "location_type", "parent_station", "stop_area_id"
    ],
    "calendar_dates.txt": [
        "service_id", "date", "exception_type"
    ],
}

BRONZE_TABLES = {
    "routes.txt":         "bronze.routes",
    "trips.txt":          "bronze.trips",
    "stop_times.txt":     "bronze.stop_times",
    "stops.txt":          "bronze.stops",
    "calendar_dates.txt": "bronze.calendar_dates",
}


def get_connection() -> pyodbc.Connection:
    conn_str = os.getenv("DB_CONNECTION_STRING")
    if not conn_str:
        raise EnvironmentError("DB_CONNECTION_STRING not set in .env")
    return pyodbc.connect(conn_str)


def log_load(cursor, period_key: str, snapshot_date: str,
             source_file: str, gtfs_file: str, rows: int) -> int:
    """Insert a load_log row and return the generated load_id."""
    cursor.execute("""
        INSERT INTO bronze.load_log
            (period_key, snapshot_date, source_file, gtfs_file, rows_loaded)
        OUTPUT INSERTED.load_id
        VALUES (?, ?, ?, ?, ?)
    """, period_key, snapshot_date, source_file, gtfs_file, rows)
    return cursor.fetchone()[0]


def load_gtfs_file_to_bronze(
    conn: pyodbc.Connection,
    period_key: str,
    snapshot_date: str,
    gtfs_file: str,
    df: pd.DataFrame
) -> int:
    """
    Load a single GTFS DataFrame into its bronze table.
    Returns rows inserted.
    """
    table = BRONZE_TABLES[gtfs_file]
    expected_cols = COLUMN_MAPS[gtfs_file]

    # Align df columns — add missing ones as None, drop extras
    for col in expected_cols:
        if col not in df.columns:
            df[col] = None
    df = df[expected_cols].copy()

    # Add ETL metadata columns
    df.insert(0, "etl_load_id", 0)          # placeholder, updated after log
    df.insert(1, "snapshot_date", snapshot_date)
    df.insert(2, "period_key", period_key)

    # Replace NaN with None for SQL Server
    # df = df.where(pd.notnull(df), None)
    df = df.astype(object).where(pd.notnull(df), None)

    cursor = conn.cursor()
    cursor.fast_executemany = True

    source_file = f"{KODA_OPERATOR}_{snapshot_date}.zip"

    # Log the load first to get load_id
    load_id = log_load(
        cursor, period_key, snapshot_date,
        source_file, gtfs_file, len(df)
    )

    # Update the load_id column
    df["etl_load_id"] = load_id

    # Build parameterised INSERT
    placeholders = ", ".join(["?"] * len(df.columns))
    cols = ", ".join(df.columns)
    sql = f"INSERT INTO {table} ({cols}) VALUES ({placeholders})"


    # Insert in chunks to avoid memory issues with stop_times
    chunk_size = 50_000
    total = 0
    for i in range(0, len(df), chunk_size):
        chunk = df.iloc[i:i + chunk_size]
        cursor.fast_executemany = True
        cursor.executemany(sql, chunk.values.tolist())
        total += len(chunk)
        if gtfs_file == "stop_times.txt":
            log.info(f"    {table}: {total:,} / {len(df):,} rows inserted...")

    conn.commit()
    log.info(f"  ✓ {table}: {total:,} rows → load_id {load_id}")
    return total


def load_period(period_key: str, snapshot_date: str, conn: pyodbc.Connection):
    """Load all GTFS files for one period into bronze."""
    archive_path = DATA_RAW / f"{KODA_OPERATOR}_{snapshot_date}.zip"
    if not archive_path.exists():
        log.error(f"Archive not found: {archive_path}. Run koda_fetch.py first.")
        return

    log.info(f"\n{'='*60}")
    log.info(f"Loading {period_key} ({snapshot_date}) → bronze")
    log.info(f"{'='*60}")

    with zipfile.ZipFile(archive_path) as z:
        available = z.namelist()

        for gtfs_file in GTFS_FILES:
            matches = [n for n in available if n.endswith(gtfs_file)]
            if not matches:
                log.warning(f"  {gtfs_file} not found in archive — skipping.")
                continue

            log.info(f"  Reading {gtfs_file}...")
            with z.open(matches[0]) as f:
                df = pd.read_csv(f, dtype=str, low_memory=False)
            log.info(f"  {len(df):,} rows read.")

            load_gtfs_file_to_bronze(conn, period_key, snapshot_date, gtfs_file, df)


def check_already_loaded(conn: pyodbc.Connection, period_key: str) -> bool:
    """Return True if this period already has data in bronze.load_log."""
    cursor = conn.cursor()
    cursor.execute(
        "SELECT COUNT(*) FROM bronze.load_log WHERE period_key = ?",
        period_key
    )
    return cursor.fetchone()[0] > 0


# ── Entry point ───────────────────────────────────────────────────────────────

if __name__ == "__main__":
    log.info("Phase 2: Loading GTFS data into Bronze layer")

    conn = get_connection()
    log.info("Connected to SQL Server.")

    for period_key, snapshot_date in ANALYSIS_DATES.items():
        if check_already_loaded(conn, period_key):
            log.info(f"  {period_key} already loaded — skipping. "
                     f"(Delete from bronze tables to reload.)")
            continue
        load_period(period_key, snapshot_date, conn)

    conn.close()
    log.info("\nBronze load complete.")
