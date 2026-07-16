"""
make_charts.py — generates the charts in /charts from the `olist` database.

Usage:
    pip3 install matplotlib pandas psycopg2-binary
    python3 make_charts.py

Reads the views/tables built by sql/02–05. Writes PNGs into ../charts/.
"""
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.colors as mcolors
import numpy as np

OUT = os.path.join(os.path.dirname(__file__), "..", "charts")
os.makedirs(OUT, exist_ok=True)

INK, MUTED, ACCENT, GRID = "#1a1a1a", "#8a8a8a", "#c0552e", "#e8e5e0"
plt.rcParams.update({
    "font.family": "DejaVu Sans", "font.size": 10,
    "axes.edgecolor": GRID, "axes.labelcolor": INK, "text.color": INK,
    "xtick.color": MUTED, "ytick.color": MUTED,
    "axes.spines.top": False, "axes.spines.right": False,
    "figure.facecolor": "white", "axes.facecolor": "white",
})


def get_conn():
    import psycopg2
    return psycopg2.connect(dbname="olist")


def q(sql):
    import pandas as pd
    with get_conn() as c:
        return pd.read_sql(sql, c)


# ---------- 1. cohort retention heatmap ----------
def cohort_heatmap():
    df = q("""
        WITH cs AS (SELECT cohort_month, COUNT(DISTINCT customer) n
                    FROM v_cohort_activity WHERE month_offset=0 GROUP BY 1),
        ret AS (SELECT cohort_month, month_offset, COUNT(DISTINCT customer) a
                FROM v_cohort_activity GROUP BY 1,2)
        SELECT r.cohort_month, r.month_offset,
               100.0*r.a/cs.n AS pct, cs.n AS cohort_size
        FROM ret r JOIN cs ON cs.cohort_month=r.cohort_month
        WHERE cs.n >= 100 AND r.month_offset BETWEEN 0 AND 6
    """)
    p = df.pivot(index="cohort_month", columns="month_offset", values="pct")
    sizes = df.groupby("cohort_month")["cohort_size"].first()

    fig, ax = plt.subplots(figsize=(9, 7))
    m = p.iloc[:, 1:]  # drop month 0 (always 100%)
    cmap = mcolors.LinearSegmentedColormap.from_list("r", ["#faf8f5", ACCENT])
    ax.imshow(m.values, cmap=cmap, aspect="auto", vmin=0, vmax=1.0)

    ax.set_xticks(range(len(m.columns)))
    ax.set_xticklabels([f"M{c}" for c in m.columns])
    ax.set_yticks(range(len(m.index)))
    ax.set_yticklabels([f"{d:%Y-%m}  (n={sizes[d]:,})" for d in m.index], fontsize=8)

    for i in range(m.shape[0]):
        for j in range(m.shape[1]):
            v = m.values[i, j]
            if not np.isnan(v):
                ax.text(j, i, f"{v:.2f}", ha="center", va="center",
                        fontsize=7.5, color=INK if v < 0.5 else "white")
    ax.set_title("Month-1 retention never exceeds 0.72%\nCohort retention (%), month 0 = 100% by definition",
                 fontsize=12, fontweight="bold", loc="left", pad=14)
    ax.set_xlabel("Months since first purchase")
    for s in ax.spines.values():
        s.set_visible(False)
    fig.tight_layout()
    fig.savefig(f"{OUT}/01_cohort_retention.png", dpi=150, bbox_inches="tight")
    print("wrote 01_cohort_retention.png")


# ---------- 2. segments: share of base vs share of revenue ----------
def segment_bars():
    df = q("""
        SELECT segment, COUNT(*) customers,
               100.0*COUNT(*)/SUM(COUNT(*)) OVER () pct_base,
               AVG(frequency) avg_freq, AVG(monetary) avg_clv,
               100.0*SUM(monetary)/SUM(SUM(monetary)) OVER () pct_rev
        FROM v_rfm GROUP BY segment ORDER BY 6 DESC
    """)
    fig, ax = plt.subplots(figsize=(9, 5))
    y = np.arange(len(df))
    ax.barh(y - 0.2, df.pct_base, 0.38, label="% of customers", color="#cfcac2")
    ax.barh(y + 0.2, df.pct_rev, 0.38, label="% of revenue", color=ACCENT)
    ax.set_yticks(y)
    ax.set_yticklabels(df.segment)
    ax.invert_yaxis()
    ax.set_xlabel("Percent")
    ax.legend(frameon=False, loc="lower right")
    ax.set_title("No 80/20 rule: revenue is spread across one-time buyers\nRepeat segments (Champions, Loyal, At Risk) hold only 5.5% of revenue",
                 fontsize=12, fontweight="bold", loc="left", pad=14)
    ax.grid(axis="x", color=GRID, lw=0.6)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(f"{OUT}/02_segments.png", dpi=150, bbox_inches="tight")
    print("wrote 02_segments.png")


# ---------- 3. CLV by segment ----------
def clv_bars():
    df = q("""
        SELECT segment, AVG(monetary) avg_clv, AVG(frequency) avg_freq, COUNT(*) n
        FROM v_rfm GROUP BY segment ORDER BY 2 DESC
    """)
    fig, ax = plt.subplots(figsize=(9, 5))
    cols = [ACCENT if s == "Champions" else "#cfcac2" for s in df.segment]
    b = ax.bar(df.segment, df.avg_clv, color=cols, width=0.62)
    for r, v, f, n in zip(b, df.avg_clv, df.avg_freq, df.n):
        ax.text(r.get_x() + r.get_width()/2, v + 8,
                f"R${v:,.0f}\n{f:.1f} orders\nn={n:,}",
                ha="center", fontsize=7.5, color=MUTED)
    ax.set_ylabel("Average lifetime revenue (R$)")
    ax.set_ylim(0, df.avg_clv.max() * 1.3)
    plt.setp(ax.get_xticklabels(), rotation=20, ha="right", fontsize=8.5)
    ax.set_title("Champions are worth 4.7× a lapsed one-timer\nAverage customer lifetime value by segment",
                 fontsize=12, fontweight="bold", loc="left", pad=14)
    ax.grid(axis="y", color=GRID, lw=0.6)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(f"{OUT}/03_clv_by_segment.png", dpi=150, bbox_inches="tight")
    print("wrote 03_clv_by_segment.png")


# ---------- 4. repeat customers by category ----------
def category_bars():
    df = q("""
        WITH rc AS (SELECT customer FROM fct_orders GROUP BY customer HAVING COUNT(*)>1)
        SELECT COALESCE(ct.product_category_name_english, p.product_category_name) AS category,
               COUNT(DISTINCT o.customer) AS repeat_customers
        FROM fct_orders o JOIN rc ON rc.customer=o.customer
        JOIN order_items oi ON oi.order_id=o.order_id
        JOIN products p ON p.product_id=oi.product_id
        LEFT JOIN category_translation ct ON ct.product_category_name=p.product_category_name
        GROUP BY 1 ORDER BY 2 DESC LIMIT 10
    """)
    fig, ax = plt.subplots(figsize=(9, 5))
    cols = [ACCENT if i < 4 else "#cfcac2" for i in range(len(df))]
    ax.barh(df.category, df.repeat_customers, color=cols, height=0.65)
    ax.invert_yaxis()
    for i, v in enumerate(df.repeat_customers):
        ax.text(v + 5, i, f"{v:,}", va="center", fontsize=8.5, color=MUTED)
    ax.set_xlabel("Repeat customers")
    ax.set_title("Repeat purchase clusters in home & lifestyle\nTop 10 categories by number of repeat customers",
                 fontsize=12, fontweight="bold", loc="left", pad=14)
    ax.grid(axis="x", color=GRID, lw=0.6)
    ax.set_axisbelow(True)
    fig.tight_layout()
    fig.savefig(f"{OUT}/04_repeat_categories.png", dpi=150, bbox_inches="tight")
    print("wrote 04_repeat_categories.png")


if __name__ == "__main__":
    cohort_heatmap()
    segment_bars()
    clv_bars()
    category_bars()
    print("\nAll charts written to /charts")
