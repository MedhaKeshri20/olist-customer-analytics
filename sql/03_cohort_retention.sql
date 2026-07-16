-- ============================================================
-- 03_cohort_retention.sql
-- Monthly acquisition cohorts + retention matrix.
-- Reads from fct_orders (built in 02_cleaning.sql).
-- Techniques: CTEs, MIN() OVER, DATE_TRUNC, month arithmetic,
--             conditional aggregation to pivot into a matrix.
-- ============================================================

-- ------------------------------------------------------------
-- 1. Assign each customer to a cohort = month of FIRST purchase,
--    and compute how many months after acquisition each order is.
-- ------------------------------------------------------------
DROP VIEW IF EXISTS v_cohort_activity CASCADE;
CREATE VIEW v_cohort_activity AS
WITH first_purchase AS (
    SELECT
        customer,
        MIN(order_month) AS cohort_month
    FROM fct_orders
    GROUP BY customer
),
activity AS (
    SELECT
        f.cohort_month,
        f.customer,
        o.order_month,
        -- whole months between acquisition and this order
        (EXTRACT(YEAR  FROM o.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12
      + (EXTRACT(MONTH FROM o.order_month) - EXTRACT(MONTH FROM f.cohort_month))
            AS month_offset
    FROM fct_orders o
    JOIN first_purchase f ON f.customer = o.customer
)
SELECT cohort_month, month_offset, customer
FROM activity;

-- ------------------------------------------------------------
-- 2. Retention matrix: for each cohort, distinct active customers
--    at each month offset, plus retention % vs cohort size.
-- ------------------------------------------------------------
WITH cohort_size AS (
    SELECT cohort_month, COUNT(DISTINCT customer) AS n_customers
    FROM v_cohort_activity
    WHERE month_offset = 0
    GROUP BY cohort_month
),
retention AS (
    SELECT
        cohort_month,
        month_offset,
        COUNT(DISTINCT customer) AS active_customers
    FROM v_cohort_activity
    GROUP BY cohort_month, month_offset
)
SELECT
    r.cohort_month,
    s.n_customers                                        AS cohort_size,
    r.month_offset,
    r.active_customers,
    ROUND(100.0 * r.active_customers / s.n_customers, 2) AS retention_pct
FROM retention r
JOIN cohort_size s ON s.cohort_month = r.cohort_month
ORDER BY r.cohort_month, r.month_offset;

-- ------------------------------------------------------------
-- 3. Pivoted retention matrix (months 0-6 as columns).
--    This is the version you screenshot / export to the dashboard.
-- ------------------------------------------------------------
WITH cohort_size AS (
    SELECT cohort_month, COUNT(DISTINCT customer) AS n_customers
    FROM v_cohort_activity WHERE month_offset = 0
    GROUP BY cohort_month
),
retention AS (
    SELECT cohort_month, month_offset,
           COUNT(DISTINCT customer) AS active
    FROM v_cohort_activity
    GROUP BY cohort_month, month_offset
)
SELECT
    r.cohort_month,
    s.n_customers AS cohort_size,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 0 THEN active END) / s.n_customers, 1) AS m0,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 1 THEN active END) / s.n_customers, 1) AS m1,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 2 THEN active END) / s.n_customers, 1) AS m2,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 3 THEN active END) / s.n_customers, 1) AS m3,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 4 THEN active END) / s.n_customers, 1) AS m4,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 5 THEN active END) / s.n_customers, 1) AS m5,
    ROUND(100.0 * MAX(CASE WHEN month_offset = 6 THEN active END) / s.n_customers, 1) AS m6
FROM retention r
JOIN cohort_size s ON s.cohort_month = r.cohort_month
GROUP BY r.cohort_month, s.n_customers
ORDER BY r.cohort_month;

-- ------------------------------------------------------------
-- 4. Which categories are associated with repeat customers?
--    (Repeat = customers with >1 delivered order.) This is the
--    insight that turns a matrix into a business recommendation.
-- ------------------------------------------------------------
WITH repeat_customers AS (
    SELECT customer
    FROM fct_orders
    GROUP BY customer
    HAVING COUNT(*) > 1
)
SELECT
    ct.product_category_name_english                      AS category,
    COUNT(DISTINCT o.customer)                            AS repeat_customers,
    ROUND(SUM(oi.price), 2)                               AS category_revenue
FROM fct_orders o
JOIN repeat_customers rc ON rc.customer = o.customer
JOIN order_items oi      ON oi.order_id = o.order_id
JOIN products p          ON p.product_id = oi.product_id
LEFT JOIN category_translation ct
       ON ct.product_category_name = p.product_category_name
GROUP BY ct.product_category_name_english
ORDER BY repeat_customers DESC
LIMIT 15;
