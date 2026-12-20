CREATE OR REPLACE VIEW silver_customer_tier_history AS
SELECT customer_key,
       email_hash,
       CAST(join_date AS DATE)       AS join_date,
       tier,
       CAST(tier_valid_from AS DATE) AS tier_valid_from,
       CAST(tier_valid_to AS DATE)   AS tier_valid_to,
       province,
       age_band,
       is_active
FROM data_analytics.data_analytics.dim_customer;

-- One row per customer_key (current tier). Safe for 1:1 joins.
CREATE OR REPLACE VIEW silver_customer_current AS
SELECT customer_key, email_hash, join_date, tier AS current_tier, province, age_band, is_active
FROM (
  SELECT c.*, ROW_NUMBER() OVER (PARTITION BY customer_key ORDER BY tier_valid_from DESC) AS rn
  FROM silver_customer_tier_history c
) x
WHERE rn = 1;

-- Person-level identity: the same email_hash appears under several customer_keys
-- (duplicate loyalty records). person_id = email_hash.
CREATE OR REPLACE VIEW silver_member_person AS
SELECT email_hash AS person_id,
       MIN(join_date)           AS first_join_date,
       COUNT(DISTINCT customer_key) AS customer_keys,
       MAX(CASE WHEN is_active THEN 1 ELSE 0 END) AS any_active_record
FROM silver_customer_current
GROUP BY email_hash;

-- Product cost: ONE row per product. Latest dated cost wins; undated rows only
-- used when no dated row exists. (Assumption - see SUBMISSION.md.)
CREATE OR REPLACE VIEW silver_product_cost AS
SELECT product_key, cost_price, as_of AS cost_as_of, note AS cost_note
FROM (
  SELECT g.*,
         ROW_NUMBER() OVER (PARTITION BY product_key
                            ORDER BY CASE WHEN as_of IS NULL THEN 0 ELSE 1 END DESC, as_of DESC) AS rn
  FROM data_analytics.data_analytics.product_cost_greg g
) x
WHERE rn = 1;

CREATE OR REPLACE VIEW silver_product AS
SELECT p.product_key, p.product_name, p.category, p.subcategory, p.is_script,
       p.list_price, p.fee_band,
       c.cost_price, c.cost_as_of
FROM data_analytics.data_analytics.dim_product p
LEFT JOIN silver_product_cost c ON c.product_key = p.product_key;

CREATE OR REPLACE VIEW silver_store AS
SELECT store_key, store_name, province AS store_province, store_format,
       CAST(opened_date AS DATE) AS opened_date
FROM data_analytics.data_analytics.dim_store;

CREATE OR REPLACE VIEW silver_date AS
SELECT CAST(date_key AS DATE) AS date_key, year, month, month_name, quarter,
       day_of_week, is_weekend, fiscal_year, fiscal_quarter, fiscal_period,
       fiscal_week, fiscal_period_label,
       CONCAT(CAST(year AS STRING), '-', LPAD(CAST(month AS STRING), 2, '0')) AS calendar_month
FROM data_analytics.data_analytics.dim_date;

-- ---------- GOLD: sales line (the merged fact) -------------------------
-- Grain: 1 row per sales_line_key. No fan-out: every join is 1:1 on its key
-- (customer tier is point-in-time, product cost is deduplicated).
-- Measures:
--   gross_amount            till value before discount (negative on returns)
--   discount_amount         discount given
--   merch_net_sales         gross - discount            (excludes dispensing fee)
--   dispensing_fee          fee charged on script lines (service income, not product sales)
--   total_revenue           merch_net_sales + dispensing_fee  (= net_amount in source)
CREATE OR REPLACE VIEW gold_sales_line AS
SELECT s.sales_line_key,
       s.transaction_id,
       s.date_key,
       d.calendar_month, d.fiscal_year, d.fiscal_period, d.fiscal_period_label, d.fiscal_quarter,
       s.store_key, st.store_name, st.store_province, st.store_format,
       s.customer_key,
       CASE WHEN s.customer_key IS NULL THEN 0 ELSE 1 END AS is_member_line,
       cp.email_hash   AS person_id,
       ch.tier         AS tier_at_purchase,
       cp.current_tier,
       s.product_key, p.category, p.subcategory, p.is_script, p.fee_band,
       p.cost_price,
       s.quantity,
       CASE WHEN s.quantity < 0 THEN 1 ELSE 0 END AS is_return,
       s.gross_amount,
       s.discount_amount,
       s.discount_funder,
       s.dispensing_fee,
       s.gross_amount - s.discount_amount                       AS merch_net_sales,
       s.net_amount                                             AS total_revenue,
       s.quantity * p.cost_price                                AS est_cogs
FROM data_analytics.data_analytics.fact_sales_line s
JOIN silver_date d            ON d.date_key = CAST(s.date_key AS DATE)
JOIN silver_store st          ON st.store_key = s.store_key
JOIN silver_product p         ON p.product_key = s.product_key
LEFT JOIN silver_customer_current cp ON cp.customer_key = s.customer_key
LEFT JOIN silver_customer_tier_history ch
       ON ch.customer_key = s.customer_key
      AND CAST(s.date_key AS DATE) >= ch.tier_valid_from
      AND CAST(s.date_key AS DATE) <= ch.tier_valid_to;

-- ---------- GOLD: Q1 net sales by category x fiscal period -------------
CREATE OR REPLACE VIEW gold_net_sales_category_period AS
SELECT fiscal_year, fiscal_period, fiscal_period_label, category,
       SUM(merch_net_sales)  AS merch_net_sales,
       SUM(dispensing_fee)   AS dispensing_fee,
       SUM(total_revenue)    AS total_revenue
FROM gold_sales_line
WHERE fiscal_year IN (2026, 2027)
GROUP BY fiscal_year, fiscal_period, fiscal_period_label, category;

-- ---------- GOLD: Q2 members & annual spend ----------------------------
-- Members = distinct people (email_hash), not customer records.
CREATE OR REPLACE VIEW gold_member_counts AS
SELECT COUNT(*)                                             AS customer_records,
       COUNT(DISTINCT email_hash)                           AS distinct_people,
       COUNT(DISTINCT CASE WHEN is_active THEN email_hash END) AS active_people
FROM silver_customer_current;

-- Spend per person per fiscal year (members only, returns netted).
CREATE OR REPLACE VIEW gold_member_spend_fy AS
SELECT person_id, fiscal_year,
       SUM(merch_net_sales) AS merch_net_sales,
       SUM(total_revenue)   AS total_revenue,
       COUNT(DISTINCT transaction_id) AS transactions
FROM gold_sales_line
WHERE person_id IS NOT NULL
GROUP BY person_id, fiscal_year;

CREATE OR REPLACE VIEW gold_member_avg_spend_fy AS
SELECT fiscal_year,
       COUNT(*)                    AS spending_members,
       AVG(merch_net_sales)        AS avg_merch_net_sales,
       AVG(total_revenue)          AS avg_total_revenue
FROM gold_member_spend_fy
GROUP BY fiscal_year;

-- ---------- GOLD: Q3 growth decomposition (price vs volume) -----------
-- Compare the first 6 vs last 6 complete calendar months of history.
-- Price/volume/mix by category: volume = d(units) x old avg price,
-- price = d(avg price) x new units. Units exclude returns' sign via net units.
CREATE OR REPLACE VIEW gold_monthly_cat_store AS
SELECT calendar_month, category, store_key, store_name,
       SUM(quantity)        AS units,
       SUM(merch_net_sales) AS merch_net_sales
FROM gold_sales_line
WHERE calendar_month BETWEEN '2025-01' AND '2026-06'   -- 2026-07 is a partial month
GROUP BY calendar_month, category, store_key, store_name;

CREATE OR REPLACE VIEW gold_growth_by_category AS
WITH h AS (
  SELECT category,
         CASE WHEN calendar_month <= '2025-06' THEN 'base' ELSE NULL END AS b,
         CASE WHEN calendar_month >= '2026-01' THEN 'curr' ELSE NULL END AS c,
         units, merch_net_sales
  FROM gold_monthly_cat_store
),
agg AS (
  SELECT category,
         SUM(CASE WHEN b IS NOT NULL THEN units END)             AS u0,
         SUM(CASE WHEN b IS NOT NULL THEN merch_net_sales END)   AS s0,
         SUM(CASE WHEN c IS NOT NULL THEN units END)             AS u1,
         SUM(CASE WHEN c IS NOT NULL THEN merch_net_sales END)   AS s1
  FROM h GROUP BY category
)
SELECT category, s0 AS base_sales_2025H1, s1 AS curr_sales_2026H1,
       s1 - s0                         AS total_change,
       (u1 - u0) * (s0 / u0)           AS volume_effect,
       (s1 / u1 - s0 / u0) * u1        AS price_effect,
       u0 AS base_units, u1 AS curr_units
FROM agg;

CREATE OR REPLACE VIEW gold_growth_by_store AS
WITH agg AS (
  SELECT store_key, store_name,
         SUM(CASE WHEN calendar_month <= '2025-06' THEN units END)             AS u0,
         SUM(CASE WHEN calendar_month <= '2025-06' THEN merch_net_sales END)   AS s0,
         SUM(CASE WHEN calendar_month >= '2026-01' THEN units END)             AS u1,
         SUM(CASE WHEN calendar_month >= '2026-01' THEN merch_net_sales END)   AS s1
  FROM gold_monthly_cat_store GROUP BY store_key, store_name
)
SELECT store_key, store_name, s0 AS base_sales_2025H1, s1 AS curr_sales_2026H1,
       s1 - s0                  AS total_change,
       (u1 - u0) * (s0 / u0)    AS volume_effect,
       (s1 / u1 - s0 / u0) * u1 AS price_effect
FROM agg;

-- ---------- GOLD: Q4 category profitability & Marketing reconciliation
CREATE OR REPLACE VIEW gold_category_margin AS
SELECT category,
       SUM(merch_net_sales)                  AS merch_net_sales,
       SUM(est_cogs)                         AS est_cogs,
       SUM(merch_net_sales) - SUM(est_cogs)  AS est_gross_profit,
       SUM(CASE WHEN cost_price IS NULL THEN merch_net_sales ELSE 0 END) AS sales_without_cost
FROM gold_sales_line
GROUP BY category;

-- Marketing "sales_value" vs gold, by month x category, with each driver isolated.
CREATE OR REPLACE VIEW gold_mkt_reconciliation AS
SELECT m.month AS calendar_month, m.category,
       m.sales_value                              AS mkt_sales_value,
       g.gross_all                                AS gold_gross_incl_returns,
       g.gross_excl_returns                       AS gold_gross_excl_returns,
       g.returns_gross                            AS gold_returns_gross,
       g.discounts                                AS gold_discounts,
       g.merch_net                                AS gold_merch_net_sales,
       g.fees                                     AS gold_dispensing_fee,
       g.total_rev                                AS gold_total_revenue,
       m.sales_value - g.merch_net                AS diff_vs_merch_net
FROM data_analytics.data_analytics.mkt_category_month m
LEFT JOIN (
  SELECT calendar_month, category,
         SUM(gross_amount)                                           AS gross_all,
         SUM(CASE WHEN is_return = 0 THEN gross_amount ELSE 0 END)   AS gross_excl_returns,
         SUM(CASE WHEN is_return = 1 THEN gross_amount ELSE 0 END)   AS returns_gross,
         SUM(discount_amount)                                        AS discounts,
         SUM(merch_net_sales)                                        AS merch_net,
         SUM(dispensing_fee)                                         AS fees,
         SUM(total_revenue)                                          AS total_rev
  FROM gold_sales_line GROUP BY calendar_month, category
) g ON g.calendar_month = m.month AND g.category = m.category;

-- ---------- GOLD: Q5 campaign analysis ---------------------------------
-- Campaign audience may list a customer more than once / duplicate people.
CREATE OR REPLACE VIEW silver_campaign_audience AS
SELECT a.campaign_id, a.audience_group, a.`cust;omer_key` AS customer_key,
       c.email_hash AS person_id,
       CAST(a.sent_date AS DATE) AS sent_date,
       c.join_date
FROM data_analytics.data_analytics.fact_campaign_audience a
LEFT JOIN silver_customer_current c ON c.customer_key = a.`cust;omer_key`;

-- Spend in the 12 weeks after the campaign start (2026-03-02, = treatment send date)
-- and the 12 weeks BEFORE, per audience customer (zero if no purchases).
CREATE OR REPLACE VIEW gold_campaign_customer_spend AS
SELECT a.campaign_id, a.audience_group, a.customer_key, a.person_id, a.join_date,
       COALESCE(SUM(CASE WHEN s.date_key >= DATE '2026-03-02'
                          AND s.date_key <  DATE '2026-03-02' + INTERVAL '84' DAY
                         THEN s.merch_net_sales END), 0) AS spend_post_12w,
       COALESCE(SUM(CASE WHEN s.date_key >= DATE '2026-03-02' - INTERVAL '84' DAY
                          AND s.date_key <  DATE '2026-03-02'
                         THEN s.merch_net_sales END), 0) AS spend_pre_12w
FROM silver_campaign_audience a
LEFT JOIN gold_sales_line s ON s.customer_key = a.customer_key
GROUP BY a.campaign_id, a.audience_group, a.customer_key, a.person_id, a.join_date;

CREATE OR REPLACE VIEW gold_campaign_summary AS
SELECT audience_group,
       COUNT(*)                            AS customers,
       AVG(spend_post_12w)                 AS avg_post,
       AVG(spend_pre_12w)                  AS avg_pre,
       AVG(spend_post_12w - spend_pre_12w) AS avg_change,
       STDDEV_SAMP(spend_post_12w)         AS sd_post,
       STDDEV_SAMP(spend_post_12w - spend_pre_12w) AS sd_change
FROM gold_campaign_customer_spend
GROUP BY audience_group;

-- Tier mix of treatment vs holdout (selection bias check).
CREATE OR REPLACE VIEW gold_campaign_tier_mix AS
SELECT a.audience_group, c.current_tier, COUNT(*) AS customers,
       AVG(a.spend_pre_12w) AS avg_pre_spend
FROM gold_campaign_customer_spend a
LEFT JOIN silver_customer_current c ON c.customer_key = a.customer_key
GROUP BY a.audience_group, c.current_tier;

-- ---------- GOLD: Q6 legacy report check (R01 March 2026) ---------------
CREATE OR REPLACE VIEW gold_r01_reconciliation AS
SELECT l.dimension AS category,
       l.value     AS r01_sales_value,
       g.gross_all, g.returns_gross, g.discounts, g.merch_net,
       l.value - g.gross_excl_returns AS r01_minus_gross_excl_returns
FROM data_analytics.data_analytics.legacy_report_figures l
LEFT JOIN (
  SELECT category,
         SUM(gross_amount) AS gross_all,
         SUM(CASE WHEN is_return = 1 THEN gross_amount ELSE 0 END) AS returns_gross,
         SUM(discount_amount) AS discounts,
         SUM(merch_net_sales) AS merch_net,
         SUM(CASE WHEN is_return = 0 THEN gross_amount ELSE 0 END) AS gross_excl_returns
  FROM gold_sales_line WHERE calendar_month = '2026-03' GROUP BY category
) g ON g.category = l.dimension
WHERE l.report_id = 'R01';

-- Same category, March fiscal period (P03?) vs calendar month: shows calendar vs 4-4-5 gap.
CREATE OR REPLACE VIEW gold_r01_calendar_vs_fiscal AS
SELECT category,
       SUM(CASE WHEN calendar_month = '2026-03' THEN merch_net_sales END) AS cal_mar_merch_net,
       SUM(CASE WHEN fiscal_year = 2026 AND fiscal_period = 3 THEN merch_net_sales END) AS fy26_p03_merch_net
FROM gold_sales_line
GROUP BY category;


-- ============================================================
-- FINAL: CONSOLIDATED ANALYTICAL TABLE
-- Grain: One row per sales_line_key
-- Purpose: Clean, merged dataset for reporting and dashboards
-- ============================================================

CREATE OR REPLACE TABLE gold_final_analytics AS

SELECT
    -- Sales identification
    s.sales_line_key,
    s.transaction_id,
    s.date_key,
    s.calendar_month,
    s.fiscal_year,
    s.fiscal_period,
    s.fiscal_period_label,
    s.fiscal_quarter,

    -- Store information
    s.store_key,
    COALESCE(s.store_name, 'Unknown') AS store_name,
    COALESCE(s.store_province, 'Unknown') AS store_province,
    COALESCE(s.store_format, 'Unknown') AS store_format,

    -- Customer information
    COALESCE(s.customer_key, 'Unknown') AS customer_key,
    COALESCE(s.is_member_line, 0) AS is_member_line,
    COALESCE(s.person_id, 'Unknown') AS person_id,
    COALESCE(s.tier_at_purchase, 'Unknown') AS tier_at_purchase,
    COALESCE(s.current_tier, 'Unknown') AS current_tier,

    -- Product information
    COALESCE(s.product_key, 'Unknown') AS product_key,
    COALESCE(s.category, 'Unknown') AS category,
    COALESCE(s.subcategory, 'Unknown') AS subcategory,
    COALESCE(s.is_script, FALSE) AS is_script,
    COALESCE(s.fee_band, 'Unknown') AS fee_band,

    -- Sales information
    COALESCE(s.quantity, 0) AS quantity,
    COALESCE(s.is_return, 0) AS is_return,
    COALESCE(s.gross_amount, 0) AS gross_amount,
    COALESCE(s.discount_amount, 0) AS discount_amount,
    COALESCE(s.discount_funder, 'Unknown') AS discount_funder,
    COALESCE(s.dispensing_fee, 0) AS dispensing_fee,
    COALESCE(s.merch_net_sales, 0) AS merch_net_sales,
    COALESCE(s.total_revenue, 0) AS total_revenue,

    -- Product cost and profitability
    COALESCE(s.cost_price, 0) AS cost_price,
    COALESCE(s.est_cogs, 0) AS est_cogs,

    COALESCE(s.merch_net_sales - s.est_cogs, 0)
        AS estimated_gross_profit,

    CASE
        WHEN s.merch_net_sales <> 0
        THEN (s.merch_net_sales - s.est_cogs)
             / s.merch_net_sales * 100
        ELSE 0
    END AS estimated_gross_margin_pct,

    -- Data quality indicator
    CASE
        WHEN s.cost_price IS NULL THEN 1
        ELSE 0
    END AS missing_cost_flag

FROM gold_sales_line s;


-- ============================================================
-- FINAL: DATA QUALITY CHECKS
-- ============================================================

-- Check total records
SELECT COUNT(*) AS total_records
FROM gold_final_analytics;

-- Check duplicate sales lines
SELECT sales_line_key, COUNT(*) AS duplicate_count
FROM gold_final_analytics
GROUP BY sales_line_key
HAVING COUNT(*) > 1;

-- Check NULL values across the final table
SELECT
    COUNT_IF(sales_line_key IS NULL) AS null_sales_line_key,
    COUNT_IF(transaction_id IS NULL) AS null_transaction_id,
    COUNT_IF(date_key IS NULL) AS null_date_key,
    COUNT_IF(store_name IS NULL) AS null_store_name,
    COUNT_IF(customer_key IS NULL) AS null_customer_key,
    COUNT_IF(person_id IS NULL) AS null_person_id,
    COUNT_IF(category IS NULL) AS null_category,
    COUNT_IF(quantity IS NULL) AS null_quantity,
    COUNT_IF(gross_amount IS NULL) AS null_gross_amount,
    COUNT_IF(merch_net_sales IS NULL) AS null_merch_net_sales,
    COUNT_IF(total_revenue IS NULL) AS null_total_revenue,
    COUNT_IF(est_cogs IS NULL) AS null_est_cogs
FROM gold_final_analytics;

-- View final consolidated dataset
SELECT *
FROM gold_final_analytics;
