-- ============================================================
-- 04_rfm_segmentation.sql
-- RFM (Recency, Frequency, Monetary) customer segmentation.
--
-- METHODOLOGICAL NOTE — why frequency is NOT scored with NTILE:
--   97% of Olist customers have frequency = 1. NTILE(5) must fill
--   five buckets regardless, so it splits *tied* rows arbitrarily.
--   The resulting f_score is effectively random, and the segment
--   table changes between database engines (and between runs).
--   Verified: the NTILE version produced "Champions" with the same
--   average CLV as "At Risk" (R$305 vs R$309) - i.e. the split
--   carried no information.
--
--   Fix: score frequency with explicit, deterministic thresholds.
--   Recency and monetary are near-continuous, so NTILE is safe there.
-- ============================================================

DROP VIEW IF EXISTS v_rfm CASCADE;
CREATE VIEW v_rfm AS
WITH snapshot AS (
    SELECT (MAX(purchased_at)::date + 1) AS as_of
    FROM fct_orders
),
base AS (
    SELECT
        customer,
        (SELECT as_of FROM snapshot)::date - MAX(purchased_at)::date AS recency_days,
        COUNT(DISTINCT order_id)                                     AS frequency,
        ROUND(SUM(order_value), 2)                                   AS monetary
    FROM fct_orders
    GROUP BY customer
),
scored AS (
    SELECT
        base.*,
        6 - NTILE(5) OVER (ORDER BY recency_days) AS r_score,   -- recent = 5
        CASE WHEN frequency = 1 THEN 1
             WHEN frequency = 2 THEN 3
             ELSE 5 END                           AS f_score,   -- deterministic
        NTILE(5) OVER (ORDER BY monetary)         AS m_score
    FROM base
)
SELECT
    scored.*,
    CASE
        WHEN f_score >= 5                                    THEN 'Champions'
        WHEN f_score  = 3 AND r_score >= 3                   THEN 'Loyal'
        WHEN f_score  = 3 AND r_score <= 2                   THEN 'At Risk'
        WHEN f_score  = 1 AND r_score >= 4 AND m_score >= 4   THEN 'Big Spender (one-off)'
        WHEN f_score  = 1 AND r_score >= 4                   THEN 'New / Promising'
        WHEN f_score  = 1 AND r_score <= 2 AND m_score >= 4   THEN 'Lost High-Value'
        ELSE 'Lapsed One-Timer'
    END AS segment
FROM scored;

-- ------------------------------------------------------------
-- Segment summary - the headline table.
-- avg_frequency is included deliberately: it proves the segments
-- separate on real behaviour, not on tie-breaking noise.
-- ------------------------------------------------------------
SELECT
    segment,
    COUNT(*)                                                    AS customers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)          AS pct_of_base,
    ROUND(AVG(recency_days))                                    AS avg_recency_days,
    ROUND(AVG(frequency), 2)                                    AS avg_frequency,
    ROUND(AVG(monetary), 2)                                     AS avg_clv,
    ROUND(SUM(monetary), 2)                                     AS segment_revenue,
    ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS pct_of_revenue
FROM v_rfm
GROUP BY segment
ORDER BY pct_of_revenue DESC;
