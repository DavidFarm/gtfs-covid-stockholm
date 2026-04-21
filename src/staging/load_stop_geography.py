# src/staging/load_stop_geography.py
"""
Phase 3a — Spatial join: assign every stop to its SCB DeSO zone.

Reads the SCB DeSO GeoPackage (SWEREF99TM), reprojects to WGS84,
performs a point-in-polygon join against stop lat/lon coordinates,
and writes results to silver.stop_deso_lookup and silver.deso_areas.

Run from project root:
    python src/staging/load_stop_geography.py

Only needs to run once. Safe to re-run: clears and reloads lookup tables.
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import os
import logging
import pyodbc
import pandas as pd
import geopandas as gpd
from shapely.geometry import Point
from dotenv import load_dotenv
from config.settings import DATA_RAW

load_dotenv()

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger(__name__)

DESO_GPKG = DATA_RAW / "scb_municipalities.gpkg"
STOCKHOLM_LAN = "01"


def get_connection() -> pyodbc.Connection:
    conn_str = os.getenv("DB_CONNECTION_STRING")
    if not conn_str:
        raise EnvironmentError("DB_CONNECTION_STRING not set in .env")
    return pyodbc.connect(conn_str)


def load_deso_boundaries() -> gpd.GeoDataFrame:
    if not DESO_GPKG.exists():
        raise FileNotFoundError(f"DeSO GeoPackage not found at {DESO_GPKG}")

    log.info(f"Loading DeSO boundaries from {DESO_GPKG.name}...")
    gdf = gpd.read_file(DESO_GPKG)
    log.info(f"  Total DeSO zones: {len(gdf):,}  |  CRS: {gdf.crs}")

    stockholm = gdf[gdf["lanskod"] == STOCKHOLM_LAN].copy()
    log.info(f"  Stockholm County zones: {len(stockholm):,}")

    log.info("  Reprojecting SWEREF99TM -> WGS84...")
    stockholm = stockholm.to_crs("EPSG:4326")
    return stockholm


def load_stops_from_db(conn: pyodbc.Connection) -> pd.DataFrame:
    log.info("Loading stops from silver.stops...")
    query = """
        SELECT DISTINCT stop_id, stop_name, stop_lat, stop_lon
        FROM silver.stops
        WHERE period_key  = 'pre_covid'
          AND stop_lat    IS NOT NULL
          AND stop_lon    IS NOT NULL
          AND location_type = 0
    """
    df = pd.read_sql(query, conn)
    log.info(f"  {len(df):,} unique stops loaded.")
    return df


def stops_to_geodataframe(stops_df: pd.DataFrame) -> gpd.GeoDataFrame:
    geometry = [Point(row.stop_lon, row.stop_lat) for row in stops_df.itertuples()]
    return gpd.GeoDataFrame(stops_df, geometry=geometry, crs="EPSG:4326")


def run_spatial_join(stops_gdf: gpd.GeoDataFrame, deso_gdf: gpd.GeoDataFrame) -> gpd.GeoDataFrame:
    log.info(f"Running spatial join ({len(stops_gdf):,} stops x {len(deso_gdf):,} zones)...")
    joined = gpd.sjoin(
        stops_gdf,
        deso_gdf[["desokod", "kommunkod", "lanskod", "geometry"]],
        how="left",
        predicate="within"
    )
    matched   = joined["desokod"].notna().sum()
    unmatched = joined["desokod"].isna().sum()
    log.info(f"  Matched: {matched:,}  |  Unmatched: {unmatched:,} (outside Stockholm County)")
    return joined


def write_to_db(joined: gpd.GeoDataFrame, deso_gdf: gpd.GeoDataFrame, conn: pyodbc.Connection):
    cursor = conn.cursor()
    cursor.fast_executemany = True

    log.info("Clearing existing lookup data...")
    cursor.execute("DELETE FROM silver.stop_deso_lookup")
    cursor.execute("DELETE FROM silver.deso_areas")
    conn.commit()

    # silver.deso_areas — one row per unique DeSO zone
    log.info("Writing DeSO zones to silver.deso_areas...")
    deso_rows = []
    for _, row in deso_gdf.iterrows():
        bounds = row.geometry.bounds  # minx, miny, maxx, maxy (lon, lat, lon, lat in WGS84)
        deso_rows.append((
            str(row["desokod"]),
            str(row["desokod"]),   # deso_name — no name in file, use code for now
            str(row["kommunkod"]),
            str(row["kommunkod"]), # municipality_name — will enrich in Phase 4
            str(row["lanskod"]),
            float(bounds[1]),      # bbox_min_lat
            float(bounds[3]),      # bbox_max_lat
            float(bounds[0]),      # bbox_min_lon
            float(bounds[2]),      # bbox_max_lon
        ))

    cursor.executemany("""
        INSERT INTO silver.deso_areas
            (deso_id, deso_name, municipality_code, municipality_name,
             region_code, bbox_min_lat, bbox_max_lat, bbox_min_lon, bbox_max_lon)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    """, deso_rows)
    conn.commit()
    log.info(f"  {len(deso_rows):,} DeSO zones written.")

    # silver.stop_deso_lookup — one row per stop
    log.info("Writing stop -> DeSO mapping...")
    lookup_rows = []
    for _, row in joined.iterrows():
        deso_id = str(row["desokod"]) if pd.notna(row.get("desokod")) else "UNKNOWN"
        lookup_rows.append((str(row["stop_id"]), deso_id, "spatial"))

    cursor.executemany("""
        INSERT INTO silver.stop_deso_lookup (stop_id, deso_id, match_method)
        VALUES (?, ?, ?)
    """, lookup_rows)
    conn.commit()
    log.info(f"  {len(lookup_rows):,} stop mappings written.")


if __name__ == "__main__":
    log.info("Phase 3a: Spatial join — stops -> DeSO zones")
    deso_gdf  = load_deso_boundaries()
    conn      = get_connection()
    stops_df  = load_stops_from_db(conn)
    stops_gdf = stops_to_geodataframe(stops_df)
    joined    = run_spatial_join(stops_gdf, deso_gdf)
    write_to_db(joined, deso_gdf, conn)
    conn.close()
    log.info("Done. Run verify_stop_geography.sql in SSMS to check results.")
