# config/settings.py
# Non-secret project configuration.
# Secrets (API keys, DB strings) live in .env — never here.

# ── KoDa / Trafiklab ─────────────────────────────────────────────────────────

KODA_OPERATOR = "sl"  # SL operator code in KoDa API

# Target dates for the four analysis periods.
# Format: YYYY-MM-DD
# Chosen as representative mid-April weekdays in each period.
ANALYSIS_DATES = {
    "pre_covid":    "2020-03-09",   # First normal week before restrictions
    "peak_covid":   "2020-04-08",   # Hard restriction period
    "late_covid":   "2021-04-07",   # Restrictions still in effect
    "post_covid":   "2024-04-17",   # Recovery / new normal
}

# Morning time window we care about (departure hour range, inclusive)
MORNING_WINDOW_START = 6   # 06:00
MORNING_WINDOW_END   = 9   # up to but not including 10:00

# ── Data paths ────────────────────────────────────────────────────────────────

from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DATA_RAW     = PROJECT_ROOT / "data" / "raw"
DATA_RAW.mkdir(parents=True, exist_ok=True)

# ── SQL Server ────────────────────────────────────────────────────────────────

DB_NAME = "StockholmTransit"
