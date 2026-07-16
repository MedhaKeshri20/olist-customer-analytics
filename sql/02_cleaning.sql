-- ============================================================
-- 02_cleaning.sql
-- Build a clean analytics base layer.
-- Strategy: keep raw tables untouched, expose cleaned VIEWS/TABLES
-- that every downstream query reads from. This mirrors a real
-- staging -> mart ETL pattern and keeps the pipeline reproducible.
-- ============================================================

-- ------------------------------------------------------------
-- 0. Quick data-quality probes (run these, screenshot for README)
-- ------------------------------------------------------------
-- Duplicate reviews per order?
SELECT order_id, COUNT(*) AS n
FROM order_reviews GROUP BY order_id HAVING COUNT(*) > 1
ORDER BY n DESC LIMIT 10;

-- Order status distribution (we only trust completed revenue)
SELECT order_status, COUNT(*) AS orders
FROM orders GROUP BY order_status ORDER BY orders DESC;

-- Orders with a purchase timestamp but no delivered date, etc.
SELECT
    COUNT(*)                                                        AS total_orders,
    COUNT(order_purchase_timestamp)                                AS has_purchase_ts,
    COUNT(order_delivered_customer_date)                           AS has_delivered_ts
FROM orders;

-- ------------------------------------------------------------
-- 1. Order-level revenue (items + freight), one row per order
--    order_items has one row per line item, so we aggregate.
-- ------------------------------------------------------------
DROP TABLE IF EXISTS stg_order_revenue;
CREATE TABLE stg_order_revenue AS
SELECT
    oi.order_id,
    COUNT(*)                                  AS n_items,
    ROUND(SUM(oi.price), 2)                    AS items_value,
    ROUND(SUM(oi.freight_value), 2)            AS freight_value,
    ROUND(SUM(oi.price + oi.freight_value), 2) AS order_value
FROM order_items oi
GROUP BY oi.order_id;

-- ------------------------------------------------------------
-- 2. Deduplicated reviews (keep the latest review per order)
-- ------------------------------------------------------------
DROP TABLE IF EXISTS stg_reviews;
CREATE TABLE stg_reviews AS
SELECT order_id, review_score, review_creation_date
FROM (
    SELECT
        order_id, review_score, review_creation_date,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY review_creation_date DESC
        ) AS rn
    FROM order_reviews
    WHERE order_id IS NOT NULL
) d
WHERE rn = 1;

-- ------------------------------------------------------------
-- 3. Clean order fact: valid, completed orders joined to the
--    REAL customer (customer_unique_id) with revenue attached.
--    This single table powers every downstream analysis.
-- ------------------------------------------------------------
DROP TABLE IF EXISTS fct_orders;
CREATE TABLE fct_orders AS
SELECT
    o.order_id,
    c.customer_unique_id                                   AS customer,      -- the real person
    c.customer_state,
    o.order_status,
    o.order_purchase_timestamp                             AS purchased_at,
    DATE_TRUNC('month', o.order_purchase_timestamp)::date  AS order_month,
    r.order_value,
    r.n_items,
    rv.review_score
FROM orders o
JOIN customers c            ON c.customer_id = o.customer_id
JOIN stg_order_revenue r    ON r.order_id    = o.order_id
LEFT JOIN stg_reviews rv    ON rv.order_id   = o.order_id
WHERE o.order_status = 'delivered'          -- completed revenue only
  AND o.order_purchase_timestamp IS NOT NULL
  AND r.order_value > 0;                     -- drop zero/garbage rows

-- Sanity check: how many real customers, and what % are repeat buyers?
SELECT
    COUNT(DISTINCT customer)                                             AS unique_customers,
    COUNT(*)                                                             AS orders,
    ROUND(100.0 * SUM(CASE WHEN order_rank > 1 THEN 1 ELSE 0 END)
          / COUNT(*), 2)                                                 AS pct_repeat_orders
FROM (
    SELECT customer,
           ROW_NUMBER() OVER (PARTITION BY customer ORDER BY purchased_at) AS order_rank
    FROM fct_orders
) x;
-- NOTE: Olist is famously low-repeat (~3% of customers buy again).
-- That low number is itself a finding — frame the whole project around
-- "why is repeat purchase so low, and which segments/categories buck it?"
