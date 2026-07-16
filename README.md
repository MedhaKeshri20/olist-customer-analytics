# Olist Customer Analytics — Retention, RFM & CLV in SQL

A SQL-first analysis of **96,478 delivered orders** from a real Brazilian
e-commerce marketplace (Sept 2016 – Aug 2018), answering the questions every
business actually asks: **who are our best customers, who's churning, and what
is a customer worth?**

Built entirely in PostgreSQL — cleaning, cohort retention, RFM segmentation,
and customer lifetime value.

---

## Headline finding

**Repeat customers are worth 1.9× one-time customers (R$308.53 vs R$160.73 in
lifetime revenue) — yet only 3.0% of customers ever place a second order.**

The marketplace pays to acquire customers who buy once and disappear, while the
small group that returns is demonstrably twice as valuable.

## Two defects this project catches

Most public analyses of this dataset contain at least one of the following.
Both were found, measured, and fixed here.

### 1. The join-key trap

`customer_id` is regenerated **for every order**; `customer_unique_id`
identifies the actual person across orders.

| Key used for retention | Repeat customers found |
|------------------------|------------------------|
| `customer_id` (wrong)  | **0** |
| `customer_unique_id` (correct) | **2,801** |

Building retention on `customer_id` returns **exactly zero** repeat customers.
The analysis reports 100% churn and still looks plausible. All logic here uses
`customer_unique_id`.

### 2. The NTILE tie trap

97% of customers have `frequency = 1`. `NTILE(5)` must fill five buckets
regardless, so it splits *tied* rows arbitrarily — the resulting frequency
score is noise, and the segment table changes between database engines.

Measured symptom: with NTILE-scored frequency, "Champions" and "At Risk" came
out with effectively identical value (R$305.83 vs R$309.22) — the split carried
no information.

Fix: score frequency with explicit thresholds (1 / 2 / 3+). Recency and monetary
are near-continuous, so NTILE remains appropriate for those. The corrected
segmentation is deterministic and reproduces across engines.

## The data

[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)
— 9 relational tables, ~99k orders (2016–2018). See [`data/README.md`](data/README.md).

After cleaning (delivered orders only, deduplicated reviews, line items
aggregated to order level): **96,478 orders · 93,358 unique customers ·
R$15.42M revenue · R$160.29 average order value**.

## Approach

| Step | File | What it does |
|------|------|--------------|
| 1. Schema | [`sql/01_schema.sql`](sql/01_schema.sql) | DDL for 8 tables, keys, indexes, load commands |
| 2. Cleaning | [`sql/02_cleaning.sql`](sql/02_cleaning.sql) | Dedupe reviews, aggregate line items to order revenue, filter to delivered orders, build `fct_orders` on the real customer key |
| 3. Cohort retention | [`sql/03_cohort_retention.sql`](sql/03_cohort_retention.sql) | Monthly acquisition cohorts, month-offset retention matrix, repeat-buyer categories |
| 4. RFM segmentation | [`sql/04_rfm_segmentation.sql`](sql/04_rfm_segmentation.sql) | Deterministic R/F/M scoring → labelled segments |
| 5. CLV | [`sql/05_clv.sql`](sql/05_clv.sql) | Historical value per customer, CLV by cohort and by segment |
| 6. Charts | [`scripts/make_charts.py`](scripts/make_charts.py) | Regenerates every chart in `/charts` from the database |

```bash
createdb olist
psql olist -f sql/01_schema.sql
# then run the \copy load commands at the bottom of 01_schema.sql
psql olist -f sql/02_cleaning.sql
psql olist -f sql/03_cohort_retention.sql
psql olist -f sql/04_rfm_segmentation.sql
psql olist -f sql/05_clv.sql

# charts (optional)
pip3 install matplotlib pandas psycopg2-binary
python3 scripts/make_charts.py
```

Raw query output for every step is committed under [`results/`](results/), so
the findings can be checked without running anything.

## Key findings

**1. Retention is near-zero and structural, not seasonal.**
Average month-1 retention is **0.48%**; no cohort exceeds 0.72%. Every cohort
from Oct 2016 to Jul 2018 shows the same collapse. Olist behaves like a
one-transaction marketplace.

![Cohort retention heatmap](charts/01_cohort_retention.png)

**2. Repeat buyers are worth ~2× more.**
Lifetime revenue averages **R$308.53** for repeat customers vs **R$160.73** for
one-time buyers. Mean purchase frequency across the base is **1.03**.

**3. Segments (deterministic scoring)**

| Segment | Customers | % base | Avg orders | Avg CLV | % revenue |
|---------|-----------|--------|-----------|---------|-----------|
| Lapsed One-Timer | 40,619 | 43.5% | 1.00 | R$107.60 | 28.3% |
| Big Spender (one-off) | 14,427 | 15.5% | 1.00 | R$302.04 | 28.3% |
| Lost High-Value | 13,795 | 14.8% | 1.00 | R$307.69 | 27.5% |
| New / Promising | 21,716 | 23.3% | 1.00 | R$72.90 | 10.3% |
| Loyal | 1,648 | 1.8% | 2.00 | R$293.92 | 3.1% |
| At Risk | 925 | 1.0% | 2.00 | R$285.88 | 1.7% |
| **Champions** | **228** | **0.2%** | **3.40** | **R$506.03** | **0.7%** |

![CLV by segment](charts/03_clv_by_segment.png)

Champions are worth **4.7× a lapsed one-timer** — the loyalty mechanic works,
there simply aren't enough of them (0.2% of the base). Consistency check:
Champions + Loyal + At Risk = 2,801, matching the independently computed repeat
customer count.

**4. There is no valuable loyal core — and that is the finding.**
Repeat segments together hold **5.5% of revenue**. The revenue base is
one-time buyers, split almost evenly between high-spend (Big Spender + Lost
High-Value = 55.8% of revenue) and low-spend. There is no 80/20 rule here.

![Segments: share of base vs share of revenue](charts/02_segments.png)

**5. Repeat purchase clusters in home & lifestyle.**
`bed_bath_table` (578 repeat customers), `furniture_decor` (445),
`sports_leisure` (386), `health_beauty` (336) — replenishable, browsable
categories.

![Repeat customers by category](charts/04_repeat_categories.png)

### Recommendation

CLV is AOV-dominated (frequency ≈ 1), so **frequency is the largest untapped
lever**. Two targets with the clearest economics:

- **Lost High-Value** (13,795 customers, R$307.69 avg, 27.5% of revenue) —
  they spent like Champions once and never returned. Highest-value win-back pool.
- **Big Spender (one-off)** (14,427, recent, 28.3% of revenue) — recent enough
  that a second-purchase nudge is realistic.

Pilot in the home & lifestyle categories where repeat behaviour already exists.

## SQL techniques

CTEs and layered staging (`stg_*` → `fct_*`), window functions (`NTILE`,
`ROW_NUMBER`, `MIN() OVER`, `SUM() OVER`), conditional aggregation to pivot a
retention matrix, date arithmetic and month-offset logic, multi-table joins
across the full schema, and a reproducible staging→mart pipeline.

---

### Résumé bullet

> Analysed 96k+ transactions across 8 relational tables in PostgreSQL to build
> cohort-retention, RFM segmentation and CLV models; found repeat customers
> carry 1.9× the lifetime value of one-time buyers despite a 3% repeat rate,
> and identified two methodological defects common to public analyses of this
> dataset — a join-key error reporting zero repeat customers, and NTILE
> tie-splitting producing non-reproducible segments.
