# src/analytics/build_maps.py
"""
Build two maps showing pre->post COVID bus service changes
across Stockholm County municipalities.

Outputs:
  - outputs/map_service_change.png   (static, for README / LinkedIn)
  - outputs/map_service_change.html  (interactive, hover tooltips)

Run from project root:
    python src/analytics/build_maps.py
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import os
import logging
import pyodbc
import pandas as pd
import geopandas as gpd
import matplotlib.pyplot as plt
import matplotlib.patches as mpatches
import matplotlib.colors as mcolors
import folium
from folium.features import GeoJsonTooltip
import numpy as np
from dotenv import load_dotenv
from config.settings import PROJECT_ROOT, DATA_RAW

load_dotenv()

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger(__name__)

OUTPUTS_DIR = PROJECT_ROOT / "outputs"
OUTPUTS_DIR.mkdir(exist_ok=True)

DESO_GPKG = DATA_RAW / "scb_municipalities.gpkg"
STOCKHOLM_LAN = "01"


# =============================================================================
# Data loading
# =============================================================================

def get_connection() -> pyodbc.Connection:
    conn_str = os.getenv("DB_CONNECTION_STRING")
    if not conn_str:
        raise EnvironmentError("DB_CONNECTION_STRING not set in .env")
    return pyodbc.connect(conn_str)


def load_municipality_data(conn: pyodbc.Connection) -> pd.DataFrame:
    """
    Load pre->post service change and socioeconomic attributes
    per municipality from SQL Server.
    """
    log.info("Loading municipality data from SQL Server...")
    query = """
        SELECT
            ml.municipality_code,
            ml.municipality_name,
            ml.income_quintile,
            ml.income_rank,
            ml.median_income_sek,
            ml.foreign_born_pct,
            ml.area_type,
            -- Pre and post trip counts (bus only, from our earlier analysis)
            SUM(CASE WHEN g.period_key = 'pre_covid'  THEN g.morning_departures END) AS pre_trips,
            SUM(CASE WHEN g.period_key = 'peak_covid' THEN g.morning_departures END) AS peak_trips,
            SUM(CASE WHEN g.period_key = 'late_covid' THEN g.morning_departures END) AS late_trips,
            SUM(CASE WHEN g.period_key = 'post_covid' THEN g.morning_departures END) AS post_trips
        FROM silver.municipality_lookup ml
        LEFT JOIN gold.deso_service_intensity g
            ON g.municipality_code = ml.municipality_code
        GROUP BY
            ml.municipality_code,
            ml.municipality_name,
            ml.income_quintile,
            ml.income_rank,
            ml.median_income_sek,
            ml.foreign_born_pct,
            ml.area_type
    """
    df = pd.read_sql(query, conn)

    # Calculate percentage changes
    df["pct_change_pre_to_post"] = (
        (df["post_trips"] - df["pre_trips"]) / df["pre_trips"] * 100
    ).round(1)

    df["pct_change_pre_to_peak"] = (
        (df["peak_trips"] - df["pre_trips"]) / df["pre_trips"] * 100
    ).round(1)

    df["pct_change_late_to_post"] = (
        (df["post_trips"] - df["late_trips"]) / df["late_trips"] * 100
    ).round(1)

    log.info(f"  Loaded {len(df)} municipalities.")
    return df


def load_municipality_polygons() -> gpd.GeoDataFrame:
    """
    Load DeSO zones, filter to Stockholm, dissolve by municipality code
    to create municipality-level polygons.
    """
    log.info("Loading and dissolving DeSO polygons to municipality level...")
    deso = gpd.read_file(DESO_GPKG)
    stockholm = deso[deso["lanskod"] == STOCKHOLM_LAN].copy()
    stockholm = stockholm.to_crs("EPSG:4326")

    # Dissolve DeSO zones into municipality polygons
    muni = stockholm.dissolve(by="kommunkod").reset_index()
    muni = muni.rename(columns={"kommunkod": "municipality_code"})
    muni = muni[["municipality_code", "geometry"]]

    log.info(f"  {len(muni)} municipality polygons created.")
    return muni


def merge_data(
    polygons: gpd.GeoDataFrame,
    data: pd.DataFrame
) -> gpd.GeoDataFrame:
    """Merge service change data onto municipality polygons."""
    merged = polygons.merge(data, on="municipality_code", how="left")
    log.info(f"  Merged: {len(merged)} features, "
             f"{merged['pct_change_pre_to_post'].notna().sum()} with data.")
    return merged


# =============================================================================
# Static map (PNG)
# =============================================================================

def build_static_map(gdf: gpd.GeoDataFrame, output_path: Path):
    """
    Choropleth map: pre->post service change by municipality.
    Diverging colour scale: red=loss, white=neutral, green=gain.
    """
    log.info("Building static PNG map...")

    fig, ax = plt.subplots(1, 1, figsize=(14, 16))
    fig.patch.set_facecolor("#1a1a2e")
    ax.set_facecolor("#1a1a2e")

    # Colour scale: diverging, centred on 0
    vmin, vmax = -60, 60
    cmap = plt.cm.RdYlGn
    norm = mcolors.TwoSlopeNorm(vmin=vmin, vcenter=0, vmax=vmax)

    # Base layer — all municipalities
    gdf.plot(
        column="pct_change_pre_to_post",
        ax=ax,
        cmap=cmap,
        norm=norm,
        linewidth=0.8,
        edgecolor="#2a2a4a",
        missing_kwds={"color": "#444466"}
    )

    # Municipality labels
    for _, row in gdf.iterrows():
        if row.geometry is None:
            continue
        centroid = row.geometry.centroid
        name = row.get("municipality_name", "")
        pct = row.get("pct_change_pre_to_post", None)

        if pd.notna(pct):
            label = f"{name}\n{pct:+.0f}%"
        else:
            label = name

        ax.annotate(
            label,
            xy=(centroid.x, centroid.y),
            ha="center", va="center",
            fontsize=6.5,
            color="white",
            fontweight="bold",
            bbox=dict(boxstyle="round,pad=0.1", facecolor="black",
                      alpha=0.4, edgecolor="none")
        )

    # Colourbar
    sm = plt.cm.ScalarMappable(cmap=cmap, norm=norm)
    sm.set_array([])
    cbar = fig.colorbar(sm, ax=ax, fraction=0.03, pad=0.02, aspect=40)
    cbar.set_label("% change in morning bus departures\n(pre-COVID Mar 2020 → post-COVID Apr 2024)",
                   color="white", fontsize=11)
    cbar.ax.yaxis.set_tick_params(color="white")
    plt.setp(cbar.ax.yaxis.get_ticklabels(), color="white")

    # Income quintile legend
    q_colors = {
        "Q5 — Highest income\n(Danderyd, Täby, Lidingö)": "#2196F3",
        "Q1 — Lowest income\n(Botkyrka, Salem, Nykvarn)": "#FF9800",
    }
    patches = [
        mpatches.Patch(color=c, label=l)
        for l, c in q_colors.items()
    ]

    # Titles and annotations
    ax.set_title(
        "Stockholm County Bus Service:\nPre-COVID (Mar 2020) → Post-COVID (Apr 2024)",
        color="white", fontsize=16, fontweight="bold", pad=20
    )
    ax.annotate(
        "Data: Trafiklab KoDa GTFS | SCB HE0110 | Analysis: David Färm",
        xy=(0.5, 0.01), xycoords="figure fraction",
        ha="center", fontsize=9, color="#aaaacc"
    )

    ax.set_axis_off()
    plt.tight_layout()
    plt.savefig(output_path, dpi=180, bbox_inches="tight",
                facecolor=fig.get_facecolor())
    plt.close()
    log.info(f"  Saved: {output_path}")


# =============================================================================
# Interactive map (HTML / Folium)
# =============================================================================

def build_interactive_map(gdf: gpd.GeoDataFrame, output_path: Path):
    """
    Interactive folium choropleth with hover tooltips.
    Shows: municipality name, income quintile, median income,
           foreign-born %, and service changes across all four periods.
    """
    log.info("Building interactive HTML map...")

    # Centre on Stockholm County
    m = folium.Map(
        location=[59.35, 18.1],
        zoom_start=9,
        tiles="CartoDB dark_matter"
    )

    # Prepare GeoJSON — folium needs string columns for tooltips
    geo = gdf.copy()
    geo = geo.to_crs("EPSG:4326")

    # Format columns for display
    def fmt_pct(val):
        if pd.isna(val):
            return "N/A"
        return f"{val:+.1f}%"

    def fmt_sek(val):
        if pd.isna(val):
            return "N/A"
        return f"{int(val):,} kr"

    geo["pre_to_post_fmt"]   = geo["pct_change_pre_to_post"].apply(fmt_pct)
    geo["pre_to_peak_fmt"]   = geo["pct_change_pre_to_peak"].apply(fmt_pct)
    geo["late_to_post_fmt"]  = geo["pct_change_late_to_post"].apply(fmt_pct)
    geo["income_sek_fmt"]    = geo["median_income_sek"].apply(fmt_sek)
    geo["foreign_born_fmt"]  = geo["foreign_born_pct"].apply(
        lambda x: f"{x:.1f}%" if pd.notna(x) else "N/A"
    )
    geo["quintile_fmt"] = geo["income_quintile"].apply(
        lambda x: f"Q{int(x)} ({'highest' if x == 5 else 'lowest' if x == 1 else 'mid'})"
        if pd.notna(x) else "N/A"
    )
    geo["pre_trips_fmt"]  = geo["pre_trips"].apply(
        lambda x: f"{int(x):,}" if pd.notna(x) else "N/A"
    )
    geo["post_trips_fmt"] = geo["post_trips"].apply(
        lambda x: f"{int(x):,}" if pd.notna(x) else "N/A"
    )

    # Colour scale based on pre->post change
    vmin = geo["pct_change_pre_to_post"].min()
    vmax = geo["pct_change_pre_to_post"].max()

    def value_to_color(val):
        if pd.isna(val):
            return "#555577"
        # Red-White-Green diverging centred on 0
        if val < 0:
            intensity = min(abs(val) / 60, 1.0)
            r = int(255)
            g = int(255 * (1 - intensity))
            b = int(255 * (1 - intensity))
        else:
            intensity = min(val / 60, 1.0)
            r = int(255 * (1 - intensity))
            g = int(200 * intensity + 100)
            b = int(255 * (1 - intensity))
        return f"#{r:02x}{g:02x}{b:02x}"

    # Add each municipality as a GeoJSON feature with styling
    for _, row in geo.iterrows():
        if row.geometry is None:
            continue

        color = value_to_color(row.get("pct_change_pre_to_post"))
        name  = row.get("municipality_name", "Unknown")

        popup_html = f"""
        <div style="font-family: Arial; font-size: 13px; min-width: 220px;">
            <b style="font-size:15px">{name}</b><br>
            <hr style="margin:4px 0">
            <b>Income:</b> {row.get('income_sek_fmt','N/A')} median &nbsp;
                          ({row.get('quintile_fmt','N/A')})<br>
            <b>Foreign-born:</b> {row.get('foreign_born_fmt','N/A')}<br>
            <hr style="margin:4px 0">
            <b>Morning bus departures:</b><br>
            &nbsp;Pre-COVID (Mar 2020): {row.get('pre_trips_fmt','N/A')}<br>
            &nbsp;Post-COVID (Apr 2024): {row.get('post_trips_fmt','N/A')}<br>
            <hr style="margin:4px 0">
            <b>Service changes:</b><br>
            &nbsp;Pre → Post: <b>{row.get('pre_to_post_fmt','N/A')}</b><br>
            &nbsp;Pre → Peak COVID: {row.get('pre_to_peak_fmt','N/A')}<br>
            &nbsp;Late COVID → Post: {row.get('late_to_post_fmt','N/A')}<br>
        </div>
        """

        folium.GeoJson(
            row.geometry.__geo_interface__,
            style_function=lambda feature, c=color: {
                "fillColor":   c,
                "color":       "#333355",
                "weight":      1.5,
                "fillOpacity": 0.75,
            },
            highlight_function=lambda feature: {
                "fillOpacity": 0.95,
                "weight":      2.5,
                "color":       "white",
            },
            tooltip=name,
            popup=folium.Popup(popup_html, max_width=280),
        ).add_to(m)

    # Legend
    legend_html = """
    <div style="position: fixed; bottom: 40px; left: 40px; z-index: 1000;
                background: rgba(20,20,40,0.92); padding: 14px 18px;
                border-radius: 8px; border: 1px solid #555577;
                font-family: Arial; color: white; font-size: 12px;">
        <b style="font-size:13px">Bus service change<br>Mar 2020 → Apr 2024</b>
        <div style="margin-top:8px">
            <span style="background:#ff2222;padding:2px 10px">&nbsp;</span>
            Major loss (&lt;-30%)<br>
            <span style="background:#ff9999;padding:2px 10px">&nbsp;</span>
            Minor loss (-10% to -30%)<br>
            <span style="background:#ffffcc;padding:2px 10px">&nbsp;</span>
            Stable (-10% to +10%)<br>
            <span style="background:#99dd99;padding:2px 10px">&nbsp;</span>
            Growth (+10% to +30%)<br>
            <span style="background:#22aa22;padding:2px 10px">&nbsp;</span>
            Major growth (&gt;+30%)
        </div>
        <div style="margin-top:8px; font-size:10px; color:#aaaacc">
            Click municipality for details<br>
            Data: Trafiklab KoDa | SCB HE0110<br>
            Analysis: David Färm
        </div>
    </div>
    """
    m.get_root().html.add_child(folium.Element(legend_html))

    # Title
    title_html = """
    <div style="position: fixed; top: 15px; left: 50%; transform: translateX(-50%);
                z-index: 1000; background: rgba(20,20,40,0.92);
                padding: 10px 20px; border-radius: 8px;
                font-family: Arial; color: white; text-align: center;">
        <b style="font-size:15px">Stockholm County: Bus Service Before & After COVID</b><br>
        <span style="font-size:11px; color:#aaaacc">
            Morning departures (06:00-09:59) | Click any municipality for details
        </span>
    </div>
    """
    m.get_root().html.add_child(folium.Element(title_html))

    m.save(str(output_path))
    log.info(f"  Saved: {output_path}")


# =============================================================================
# Entry point
# =============================================================================

if __name__ == "__main__":
    log.info("Building Stockholm County service change maps")

    conn     = get_connection()
    data     = load_municipality_data(conn)
    conn.close()

    polygons = load_municipality_polygons()
    gdf      = merge_data(polygons, data)

    # Print summary for verification
    print("\n=== Service change summary by municipality ===")
    summary = (
        data[["municipality_name", "income_quintile", "foreign_born_pct",
              "pre_trips", "post_trips", "pct_change_pre_to_post"]]
        .sort_values("pct_change_pre_to_post")
        .to_string(index=False)
    )
    print(summary)

    # Build maps
    build_static_map(gdf, OUTPUTS_DIR / "map_service_change.png")
    build_interactive_map(gdf, OUTPUTS_DIR / "map_service_change.html")

    log.info(f"\nDone. Outputs saved to: {OUTPUTS_DIR}")
    log.info("  map_service_change.png  — for README / LinkedIn")
    log.info("  map_service_change.html — interactive, open in browser")
