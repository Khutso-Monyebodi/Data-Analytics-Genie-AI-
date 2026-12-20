# Retail Sales Analytics & Business Intelligence Project

## Project Overview

This project focuses on analysing retail sales data to generate actionable business insights and support data-driven decision-making. The analysis was conducted using SQL in Databricks, following a structured data transformation approach to prepare clean, reliable and analysis-ready datasets.

The project explores key business areas, including sales performance, customer behaviour, product profitability, store performance, promotional effectiveness and sales growth.

Databricks Genie AI was used to support exploratory analysis, generate visualisations, interpret results and develop business recommendations.

## Business Objectives

The primary objectives of this project were to:

- Analyse overall retail sales and revenue performance.
- Identify top-performing and underperforming product categories.
- Evaluate customer purchasing behaviour and loyalty tier performance.
- Compare sales performance across stores, provinces and store formats.
- Investigate sales growth drivers through price and volume decomposition.
- Evaluate product profitability using estimated cost of goods sold (COGS).
- Assess the impact of discounts on sales and profitability.
- Analyse customer returns and purchasing patterns.
- Generate actionable recommendations to improve business performance.

## Tools & Technologies

| Tool | Purpose |
|---|---|
| Databricks | Data processing, transformation and analytics |
| SQL | Data cleaning, data modelling, joins and analytical queries |
| Databricks Genie AI | Natural-language data analysis and business insights |
| GitHub | Project documentation and version control |

## Data Architecture

The project followed a Medallion Architecture approach, separating data processing into different layers.

### 1. Silver Layer – Data Preparation

The Silver layer focused on cleaning, standardising and preparing the source datasets for analysis.

Key activities included:

- Standardising date formats and data types.
- Identifying and handling duplicate records.
- Managing customer records with multiple loyalty identifiers.
- Creating a person-level customer identifier using email hashes.
- Deduplicating product cost records.
- Preparing customer tier history.
- Creating consistent dimension tables.
- Ensuring appropriate join relationships between datasets.

### 2. Gold Layer – Business Analytics

The Gold layer focused on creating business-ready analytical views.

Key analytical datasets included:

- `gold_sales_line` – Consolidated sales transaction lines.
- `gold_net_sales_category_period` – Net sales by product category and fiscal period.
- `gold_member_counts` – Customer and loyalty membership analysis.
- `gold_member_spend_fy` – Annual customer spending.
- `gold_growth_by_category` – Price and volume growth decomposition by category.
- `gold_growth_by_store` – Sales growth decomposition by store.
- `gold_category_margin` – Category profitability analysis.
- `gold_mkt_reconciliation` – Marketing sales reconciliation.
- `gold_campaign_summary` – Campaign performance analysis.
- `gold_campaign_tier_mix` – Customer tier distribution across campaign groups.
- `gold_r01_reconciliation` – Legacy report reconciliation.
- `gold_r01_calendar_vs_fiscal` – Calendar versus fiscal sales comparison.

### 3. Final Analytical Dataset

A consolidated table, `gold_final_analytics`, was created by combining relevant sales, customer, product, store, revenue and profitability information.

The final table was designed at sales-line level, maintaining one record per `sales_line_key` to minimise duplication and prevent join fan-out.

The dataset also included derived measures such as:

- Merchandise net sales.
- Total revenue.
- Estimated COGS.
- Estimated gross profit.
- Estimated gross margin percentage.
- Return indicators.
- Missing product cost indicators.

## Key Analytical Areas

### 1. Sales Performance Analysis
Evaluated monthly and annual sales performance, including merchandise net sales, dispensing fees and total revenue.

### 2. Product Category Analysis
Identified high-performing and underperforming product categories based on sales contribution and profitability.

### 3. Customer & Loyalty Analysis
Investigated customer spending patterns, membership participation, loyalty tier performance and transaction frequency.

### 4. Store Performance Analysis
Compared store performance across provinces and store formats to identify operational strengths and areas requiring improvement.

### 5. Price & Volume Decomposition
Investigated the drivers of sales growth by separating price and volume effects across categories and stores.

### 6. Product Profitability
Evaluated estimated gross profit and gross margins using available product cost information.

### 7. Marketing & Discount Analysis
Investigated discounting patterns and reconciled marketing-reported sales against the sales fact data.

### 8. Campaign Effectiveness
Compared treatment and holdout audience spending before and after the campaign period to investigate changes in customer spending.

### 9. Returns Analysis
Investigated returns across product categories, stores and customer segments to identify potential operational concerns.

### 10. Financial Reconciliation
Compared sales figures against historical reporting data to investigate differences between gross sales, returns, discounts, merchandise net sales and total revenue.

## Databricks Genie AI – Business Intelligence

Databricks Genie AI was used to interact with the final analytical dataset through natural-language questions.

The analysis focused on generating:

- Interactive charts and visualisations.
- Key performance indicators (KPIs).
- Business performance summaries.
- Identification of trends and anomalies.
- Comparisons between business segments.
- Data-driven recommendations.

The objective was to translate technical SQL analysis into meaningful business insights that management could use for decision-making.

## Key Business Questions

The project addressed questions such as:

1. Which months and fiscal periods generated the highest and lowest sales?
2. Which product categories contribute the most to revenue and gross profit?
3. Do loyalty members generate higher spending than non-members?
4. Which customer loyalty tiers contribute the most to business revenue?
5. Which stores and provinces demonstrate the strongest sales performance?
6. Is sales growth primarily driven by price increases or higher sales volumes?
7. Which product categories generate the strongest gross margins?
8. Are discounts improving sales performance or reducing profitability?
9. Which categories and stores have the highest return activity?
10. What are the most important business insights and recommendations for improving overall performance?

## Data Quality & Validation

Several data quality checks were incorporated into the SQL transformation process to improve the reliability of the analytical datasets.

These included:

- Null value identification and treatment.
- Duplicate record identification and removal where appropriate.
- Data type standardisation.
- Date validation.
- Customer and product key validation.
- Join cardinality checks.
- Sales-line uniqueness checks.
- Missing product cost identification.
- Reconciliation of sales figures against legacy reports.

## Important Analytical Considerations

- Customer analysis uses distinct people rather than simply counting customer records, where appropriate.
- Returns are included in net sales calculations.
- Dispensing fees are treated separately from merchandise sales.
- Product profitability is estimated using available product cost information.
- Missing product costs are flagged to distinguish unavailable cost information from actual zero costs.
- Campaign comparisons are observational and should not automatically be interpreted as causal evidence of campaign effectiveness.
- Price and volume decomposition is dependent on the assumptions and comparison periods used.

## Business Value

The project demonstrates how structured data transformation and business intelligence can support retail decision-making.

The resulting analytical framework helps management:

- Monitor sales and revenue trends.
- Understand customer purchasing behaviour.
- Improve product and category management.
- Identify store-level performance opportunities.
- Evaluate pricing and discounting strategies.
- Monitor estimated product profitability.
- Improve customer retention and loyalty initiatives.
- Make more informed commercial decisions.

## Skills Demonstrated

- SQL data transformation and analysis.
- Data cleaning and quality assurance.
- Relational data modelling.
- Medallion Architecture.
- Data aggregation and window functions.
- Common Table Expressions (CTEs).
- Business performance analysis.
- Customer segmentation.
- Revenue and profitability analysis.
- Price and volume decomposition.
- Marketing and financial reconciliation.
- Databricks Genie AI.
- Business intelligence and data storytelling.

## Conclusion

This project demonstrates the application of SQL-driven data engineering and AI-assisted business intelligence to solve practical retail business problems.

By transforming raw data into structured Silver and Gold analytical layers, the project establishes a foundation for reliable reporting and deeper business analysis.

The integration of Databricks Genie AI further demonstrates how natural-language analytics can bridge the gap between technical data analysis and business decision-making by converting data into visual insights, meaningful findings and actionable recommendations.

---

**Project Category:** Data Analytics | Business Intelligence | Retail Analytics

**Environment:** Databricks

**Primary Language:** SQL

**AI Analytics:** Databricks Genie AI
