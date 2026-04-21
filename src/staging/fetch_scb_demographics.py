# src/staging/fetch_scb_demographics.py
"""
Fetch % foreign-born (utrikes födda) per municipality from SCB PxWeb API.
Reference year: 2020 (closest pre/early COVID year with stable data).

Data source: SCB BE0101 Befolkningsstatistik
Table: Folkmängden efter region, utländsk/svensk bakgrund och kön
API: PxWeb v1 (POST) — still operational alongside v2

Run from project root:
    python src/staging/fetch_scb_demographics.py
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import os
import logging
import requests
import json
import pyodbc
import pandas as pd
from dotenv import load_dotenv

load_dotenv()

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger(__name__)

# Stockholm County municipality codes — all 26
STOCKHOLM_MUNICIPALITIES = [
    "0114", "0115", "0117", "0120", "0123", "0125",
    "0126", "0127", "0128", "0136", "0138", "0139",
    "0140", "0160", "0162", "0163", "0180", "0181",
    "0182", "0183", "0184", "0186", "0187", "0188",
    "0191", "0192"
]

# SCB PxWeb API v1 — Population by region and background
# Table: BE/BE0101/BE0101Q/UtlSvBakgFod (Utrikes/inrikes födda efter region)
SCB_API_URL = (
    "https://api.scb.se/OV0104/v1/doris/sv/ssd/"
    "BE/BE0101/BE0101E/InrUtrFoddaRegAlKon"
)

REFERENCE_YEAR = "2020"


def get_connection() -> pyodbc.Connection:
    conn_str = os.getenv("DB_CONNECTION_STRING")
    if not conn_str:
        raise EnvironmentError("DB_CONNECTION_STRING not set in .env")
    return pyodbc.connect(conn_str)


def fetch_foreign_born() -> pd.DataFrame:
    """
    Fetch population by Swedish/foreign background per municipality.
    Returns DataFrame with municipality_code, total_pop, foreign_born_count,
    foreign_born_pct for the reference year.
    """
    log.info(f"Fetching SCB foreign-born data for year {REFERENCE_YEAR}...")

    # PxWeb JSON query — all municipalities, all backgrounds, both sexes
    query = {
        "query": [
            {
                "code": "Region",
                "selection": {
                    "filter": "item",
                    "values": STOCKHOLM_MUNICIPALITIES
                }
            },
            {
                "code": "Fodelseregion",
                "selection": {
                    "filter": "item",
                    "values": ["09", "11"]
                }
            },
            {
                "code": "Tid",
                "selection": {
                    "filter": "item",
                    "values": [REFERENCE_YEAR]
                }
            }
        ],
        "response": {"format": "json"}
}
    response = requests.post(SCB_API_URL, json=query, timeout=30)

    if response.status_code != 200:
        log.error(f"SCB API returned {response.status_code}: {response.text[:500]}")
        raise RuntimeError(f"SCB API error: {response.status_code}")

    data = response.json()
    log.info(f"  Received {len(data.get('data', []))} rows from SCB API.")

    # Parse the response
    rows = []
    for item in data.get("data", []):
        keys = item["key"]
        value = item["values"][0]
        rows.append({
            "municipality_code": keys[0],
            "background":        keys[1],   # "09"=inrikes, "11"=utrikes
            "year":              keys[2],
            "count":             int(value) if value not in ["..", ""] else 0
        })

    df = pd.DataFrame(rows)

    # Aggregate: sum both sexes, pivot inrikes/utrikes
    agg = df.groupby(["municipality_code", "background"])["count"].sum().reset_index()
    pivot = agg.pivot(index="municipality_code", columns="background", values="count").reset_index()
    pivot.columns.name = None
    # pivot = pivot.rename(columns={"1": "inrikes_born", "2": "foreign_born"})
    pivot = pivot.rename(columns={"09": "inrikes_born", "11": "foreign_born"})

    pivot["total_pop"]       = pivot["inrikes_born"] + pivot["foreign_born"]
    pivot["foreign_born_pct"] = (
        pivot["foreign_born"] / pivot["total_pop"] * 100
    ).round(1)

    log.info(f"  Processed {len(pivot)} municipalities.")
    return pivot


def update_municipality_lookup(df: pd.DataFrame, conn: pyodbc.Connection):
    """
    Add foreign_born_pct column to silver.municipality_lookup if not present,
    then update with fetched data.
    """
    cursor = conn.cursor()

    # Add column if it doesn't exist
    cursor.execute("""
        IF NOT EXISTS (
            SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
            WHERE TABLE_SCHEMA = 'silver'
              AND TABLE_NAME   = 'municipality_lookup'
              AND COLUMN_NAME  = 'foreign_born_pct'
        )
        ALTER TABLE silver.municipality_lookup
        ADD foreign_born_pct DECIMAL(5,1) NULL,
            total_population  INT         NULL,
            foreign_born_count INT        NULL,
            demographic_year  SMALLINT    NULL;
    """)
    conn.commit()

    # Update each municipality
    updated = 0
    for _, row in df.iterrows():
        cursor.execute("""
            UPDATE silver.municipality_lookup
            SET foreign_born_pct  = ?,
                total_population  = ?,
                foreign_born_count = ?,
                demographic_year  = ?
            WHERE municipality_code = ?
        """,
            float(row["foreign_born_pct"]),
            int(row["total_pop"]),
            int(row["foreign_born"]),
            int(REFERENCE_YEAR),
            str(row["municipality_code"])
        )
        if cursor.rowcount > 0:
            updated += 1

    conn.commit()
    log.info(f"  Updated {updated} municipalities in silver.municipality_lookup.")


def print_summary(df: pd.DataFrame):
    """Print a ranked summary for verification."""
    print("\n=== Foreign-born % by municipality (Stockholm County, 2020) ===")
    print(f"{'Municipality':<12} {'Foreign %':>10} {'Foreign':>10} {'Total':>10}")
    print("-" * 45)

    # Join names from our known list for display
    names = {
        "0114": "Upplands Väsby", "0115": "Vallentuna",    "0117": "Österåker",
        "0120": "Värmdö",         "0123": "Järfälla",       "0125": "Ekerö",
        "0126": "Huddinge",       "0127": "Botkyrka",       "0128": "Salem",
        "0136": "Haninge",        "0138": "Tyresö",         "0139": "Upplands-Bro",
        "0140": "Nykvarn",        "0160": "Täby",           "0162": "Danderyd",
        "0163": "Sollentuna",     "0180": "Stockholm",      "0181": "Södertälje",
        "0182": "Nacka",          "0183": "Sundbyberg",     "0184": "Solna",
        "0186": "Lidingö",        "0187": "Vaxholm",        "0188": "Norrtälje",
        "0191": "Sigtuna",        "0192": "Nynäshamn"
    }

    display = df.copy()
    display["name"] = display["municipality_code"].map(names)
    display = display.sort_values("foreign_born_pct", ascending=False)

    for _, row in display.iterrows():
        print(f"{row['name']:<20} {row['foreign_born_pct']:>8.1f}%"
              f" {int(row['foreign_born']):>10,} {int(row['total_pop']):>10,}")


# ── Entry point ───────────────────────────────────────────────────────────────

if __name__ == "__main__":
    log.info("Fetching SCB demographic data for Stockholm County municipalities")

    try:
        df = fetch_foreign_born()
        print_summary(df)

        conn = get_connection()
        update_municipality_lookup(df, conn)
        conn.close()

        log.info("\nDemographic data loaded successfully.")
        log.info("silver.municipality_lookup now includes foreign_born_pct.")

    except Exception as e:
        log.error(f"Failed: {e}", exc_info=True)
        log.info("\nFallback: if the API URL has changed, check:")
        log.info("  https://www.statistikdatabasen.scb.se/pxweb/sv/ssd/")
        log.info("  Navigate: BE > BE0101 > BE0101Q > UtlSvBakgFod")
