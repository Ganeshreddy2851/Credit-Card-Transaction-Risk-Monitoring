# Credit Card Transaction Risk Monitoring

> An end-to-end transaction risk scoring system built in SQL Server, Excel, and Tableau — simulating the fraud detection workflow used by financial services and payments companies.

---

## Overview

Built a complete risk analyst workflow on 50,000 synthetic credit card transactions: schema design, data loading, a four-signal SQL scoring engine that writes composite 0–100 risk scores back to the database, an Excel investigation workbook with interactive threshold controls, and a four-panel Tableau dashboard with live drill-down interactivity.

**Core question:** *Given 50,000 transactions across 2,000 accounts, which accounts pose the highest fraud risk — and why?*

---

## Project Structure

```
├── 01_schema.sql               # CREATE TABLE statements, FK constraints, indexes
├── 02_load_data.sql            # BULK INSERT with staging tables + CHAR(13) stripping
├── 03_velocity_check.sql       # Signal 1: transaction burst detection
├── 04_geo_anomaly.sql          # Signal 2: impossible travel self-join
├── 05_card_testing.sql         # Signal 3: LAG()-based decline pattern detection
├── 06_mcc_risk.sql             # Signal 4: MCC risk tier weighting
├── 07_composite_score.sql      # Combined scoring engine + UPDATE + watchlist view
├── 08_excel_exports.sql        # Export queries for Excel workbook
├── data/
│   ├── customers.csv           # 2,000 synthetic customer accounts
│   ├── merchants.csv           # 300 merchants with MCC codes and risk tiers
│   └── transactions.csv        # 50,000 transactions with injected fraud patterns
└── README.md
```

---

## Dataset

| Table | Rows | Description |
|---|---|---|
| customers | 2,000 | Account demographics, credit limits, home country |
| merchants | 300 | MCC codes, risk tiers (Low/Medium/High), merchant country |
| transactions | 50,000 | 12 months of card activity with deliberate fraud patterns |

**Fraud patterns injected:**
- 40 card-testing rings (rapid consecutive declines followed by small approval, 1–4 AM)
- 60 impossible travel pairs (same account, two countries, 15–90 minute gap)
- 80 new-account high-risk MCC fraud transactions (accounts < 60 days old, gambling/crypto merchants)

---

## Phase 1 — Schema Design

Three-table relational schema with production-style design decisions:

- **Natural keys** (`account_id`, `merchant_id`) mirror real card network account references
- **`risk_score` starts NULL** — populated by the scoring engine, not at load time, separating raw data from derived risk intelligence
- **5 targeted indexes** covering the three core query patterns: velocity checks, geo-anomaly self-joins, MCC rollups

```sql
-- Example: index designed specifically for velocity check queries
CREATE NONCLUSTERED INDEX ix_transactions_account_datetime
    ON dbo.transactions (account_id, txn_datetime)
    INCLUDE (txn_amount, is_declined, txn_country);
```

---

## Phase 2 — Risk Scoring Engine

### Signal 1: Velocity Check
Detects transaction bursts using `COUNT() OVER (PARTITION BY account_id, hour_bucket)`.

```sql
WITH hourly_buckets AS (
    SELECT
        txn_id, account_id, txn_datetime, txn_amount,
        DATEADD(HOUR, DATEDIFF(HOUR, 0, txn_datetime), 0) AS hour_bucket
    FROM dbo.transactions
),
velocity_counts AS (
    SELECT *, COUNT(*) OVER (PARTITION BY account_id, hour_bucket) AS txns_in_hour
    FROM hourly_buckets
)
SELECT account_id, hour_bucket, txns_in_hour
FROM velocity_counts WHERE txns_in_hour >= 3
ORDER BY txns_in_hour DESC;
```

**Result:** Card-testing rings surfaced as 8 transactions within 5 minutes, 1–4 AM, avg amount $2–4.

### Signal 2: Geo-Anomaly (Impossible Travel)
Self-join detecting same account in two countries within 180 minutes.

```sql
SELECT t1.account_id,
       t1.txn_country AS country_1, t2.txn_country AS country_2,
       DATEDIFF(MINUTE, t1.txn_datetime, t2.txn_datetime) AS minutes_apart
FROM dbo.transactions t1
JOIN dbo.transactions t2
    ON  t1.account_id   = t2.account_id
    AND t1.txn_id      <> t2.txn_id
    AND t1.txn_country <> t2.txn_country
    AND t2.txn_datetime > t1.txn_datetime
    AND DATEDIFF(MINUTE, t1.txn_datetime, t2.txn_datetime) <= 180;
```

**Result:** 116 accounts flagged at 180 min (~52% precision), 91 at 90 min (~66% precision). Threshold is a business decision based on investigation capacity vs. fraud cost.

### Signal 3: Card-Testing Pattern
`LAG()` window function detects consecutive declined transactions before an approval.

```sql
SELECT txn_id, account_id,
    CASE
        WHEN is_declined = 0
         AND LAG(is_declined,1) OVER (PARTITION BY account_id ORDER BY txn_datetime) = 1
         AND LAG(is_declined,2) OVER (PARTITION BY account_id ORDER BY txn_datetime) = 1
         AND LAG(is_declined,3) OVER (PARTITION BY account_id ORDER BY txn_datetime) = 1
         AND txn_amount < 50 THEN 'Critical'
        ...
    END AS card_test_risk_tier
FROM dbo.transactions;
```

**Result:** 40 Critical flags (3+ consecutive declines). Requiring 3 consecutive declines vs 1 reduced flagged population from 406 → 40, an 88% noise reduction.

### Signal 4: MCC Risk Weighting
Joins merchant category codes, assigns base scores with channel and geo premiums.

**Result:** High-risk MCCs dispute at 2.11% vs 0.79% for Low-risk — a 2.7x differential validating the classification statistically.

### Composite Score

| Signal | Max Points | Rationale |
|---|---|---|
| Velocity | 30 | Most actionable real-time signal |
| MCC Risk | 25 | Works on brand-new accounts with no history |
| Card-Testing | 25 | High precision when triggered |
| Geo-Anomaly | 20 | Strong but requires 2+ transactions |

### Watchlist Results

| Tier | Accounts | Dispute Rate vs Low |
|---|---|---|
| Critical | 8 | 5x higher |
| High | 21 | 3x higher |
| Medium | 15 | 1.5x higher |
| Low | 1,956 | baseline |

---

## Phase 3 — Excel Investigation Workbook

7-tab workbook for analyst investigation and SAR preparation:

- **Watchlist** — SAR-ready account summary with risk tier color coding and flag indicators
- **Txn_Detail** — Full transaction history for Critical/High accounts
- **MCC_Summary** — Dispute and decline rates by merchant category
- **Time_Pattern** — Risk scores and dispute rates by hour of day
- **Pivot_Analysis** — 4 pivot tables covering risk distribution, MCC rates, time patterns, signal co-occurrence
- **Scoring_Model** — Interactive weighted scoring calculator with adjustable threshold dropdowns
- **Summary_Dashboard** — Live KPI banner with COUNTIF formulas

---

## Phase 4 — Tableau Dashboard

Four-panel interactive risk monitoring dashboard:

| Panel | Chart Type | Key Insight |
|---|---|---|
| KPI Bar | Text tiles | 8 Critical accounts, 0.90% dispute rate |
| Risk Heatmap | Square heatmap | High-risk MCCs darkest at 1–4 AM |
| Trend Line | Dual-axis line | Stable flagged volume across 12 months |
| Account Drilldown | Filterable table | Clickable drill-down from heatmap to account |

**Interactivity:** Clicking any heatmap cell or trend line point filters the Account Drilldown table — no calculated fields required.

---

## Key Findings

1. **Card-testing is the highest-confidence single signal** — 40 accounts showed the 3-consecutive-decline pattern with near-zero legitimate explanation
2. **High-risk MCCs dispute at 2.7x the rate of Low-risk MCCs** — validating MCC classification with behavioral data, not just regulatory assumption
3. **Composite scoring reduces noise by 88%** vs single-rule detection while maintaining recall on confirmed fraud cases
4. **Threshold selection is a business decision** — geo-anomaly threshold choice moves precision from 52% to 66% but at the cost of missing real fraud cases with longer travel gaps
5. **Critical accounts dispute at 5x the Low tier rate** — model validation confirming the scoring engine captures genuine risk

---

## How to Run

**Prerequisites:** SQL Server (any edition), SSMS, Excel, Tableau Desktop or Public

```bash
# 1. Create database
CREATE DATABASE RiskProject;

# 2. Run schema
-- Open 01_schema.sql in SSMS → Execute

# 3. Update file paths in load script, then run
-- Open 02_load_data.sql → update CSV paths → Execute

# 4. Run scoring scripts in order
-- 03 through 07 in sequence

# 5. Export to Excel
-- Run 08_excel_exports.sql → export each result set to CSV

# 6. Open Tableau → connect to tableau_master.csv
```

---

## Skills Demonstrated

`T-SQL` `Window Functions (LAG, COUNT OVER)` `CTEs` `Self-Joins` `BULK INSERT` `Staging Tables` `Risk Scoring` `MCC Codes` `AML/BSA` `Tableau` `Excel Pivot Tables` `Fraud Detection` `Precision/Recall` `SAR Preparation`

---

*Built as part of a Risk Analyst portfolio targeting financial services and payments companies.*
