-- ============================================================
-- 05_clv.sql
-- Customer Lifetime Value: historical (observed) + a simple
-- predictive estimate. Ties cohorts + RFM together into the
-- headline number.
-- Techniques: aggregation, AVG/SUM, cohort join, basic modeling.
-- ============================================================

-- ------------------------------------------------------------
-- 1. Historical CLV per customer (what they've actually spent).
-- ------------------------------------------------------------
DROP VIEW IF EXISTS v_customer_value CASCADE;
CREATE VIEW v_customer_value AS
SELECT
    customer,
    MIN(purchased_at)::date                     AS first_order,
    MAX(purchased_at)::date                     AS last_order,
    COUNT(DISTINCT order_id)                     AS orders,
    ROUND(SUM(order_value), 2)                   AS total_revenue,
    ROUND(AVG(order_value), 2)                   AS avg_order_value,
    -- customer lifespan in days (0 for single-order customers)
    (MAX(purchased_at)::date - MIN(purchased_at)::date) AS lifespan_days
FROM fct_orders
GROUP BY customer;

-- ------------------------------------------------------------
-- 2. Portfolio-level CLV building blocks.
--    A classic simple CLV = AOV x purchase_frequency x lifespan.
--    With Olist's near-one-time behaviour, the honest story is
--    "observed value is dominated by AOV; repeat frequency is the
--    lever with the biggest untapped upside".
-- ------------------------------------------------------------
SELECT
    ROUND(AVG(avg_order_value), 2)                          AS avg_order_value,
    ROUND(AVG(orders), 3)                                   AS avg_orders_per_customer,
    ROUND(AVG(total_revenue), 2)                            AS avg_historical_clv,
    ROUND(AVG(total_revenue) FILTER (WHERE orders > 1), 2)  AS avg_clv_repeat_buyers,
    ROUND(AVG(total_revenue) FILTER (WHERE orders = 1), 2)  AS avg_clv_one_time
FROM v_customer_value;

-- ------------------------------------------------------------
-- 3. CLV by acquisition cohort — are newer cohorts worth more?
-- ------------------------------------------------------------
SELECT
    DATE_TRUNC('month', first_order)::date AS cohort_month,
    COUNT(*)                               AS customers,
    ROUND(AVG(total_revenue), 2)           AS avg_clv,
    ROUND(SUM(total_revenue), 2)           AS cohort_revenue,
    ROUND(AVG(orders), 3)                  AS avg_orders
FROM v_customer_value
GROUP BY DATE_TRUNC('month', first_order)
ORDER BY cohort_month;

-- ------------------------------------------------------------
-- 4. CLV by RFM segment — proves the segmentation is economically
--    meaningful (Champions should carry disproportionate value).
--    Recomputes the RFM label inline so this file runs standalone.
-- ------------------------------------------------------------
WITH snapshot AS (
    SELECT (MAX(purchased_at)::date + INTERVAL '1 day') AS as_of FROM fct_orders
),
rfm AS (
    SELECT o.customer,
           (SELECT as_of FROM snapshot)::date - MAX(o.purchased_at)::date AS recency_days,
           COUNT(DISTINCT o.order_id) AS frequency,
           ROUND(SUM(o.order_value), 2) AS monetary
    FROM fct_orders o GROUP BY o.customer
),
scored AS (
    SELECT customer, monetary,
           6 - NTILE(5) OVER (ORDER BY recency_days ASC) AS r,
           NTILE(5) OVER (ORDER BY frequency ASC)        AS f,
           NTILE(5) OVER (ORDER BY monetary ASC)         AS m
    FROM rfm
),
seg AS (
    SELECT customer, monetary,
        CASE
            WHEN r >= 4 AND f >= 4              THEN 'Champions'
            WHEN r >= 3 AND f >= 3              THEN 'Loyal'
            WHEN r >= 4 AND f <= 2             THEN 'New / Promising'
            WHEN r <= 2 AND f >= 4             THEN 'At Risk'
            WHEN r <= 2 AND f <= 2 AND m >= 4  THEN 'Cant Lose Them'
            WHEN r <= 2 AND f <= 2            THEN 'Hibernating'
            ELSE 'Needs Attention'
        END AS segment
    FROM scored
)
SELECT
    segment,
    COUNT(*)                                              AS customers,
    ROUND(AVG(monetary), 2)                               AS avg_clv,
    ROUND(SUM(monetary), 2)                               AS segment_revenue,
    ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS pct_of_revenue
FROM seg
GROUP BY segment
ORDER BY segment_revenue DESC;
