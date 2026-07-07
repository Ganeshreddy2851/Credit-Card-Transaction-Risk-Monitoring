SELECT
    t.txn_id,
    t.account_id,
    c.customer_name,
    c.home_country,
    c.account_age_days,
    c.credit_limit,
    t.txn_datetime,
    t.txn_hour,
    t.txn_dow,
    t.txn_amount,
    t.txn_type,
    t.txn_channel,
    t.txn_country,
    t.is_declined,
    t.is_disputed,
    t.dispute_outcome,
    t.risk_score,
    m.mcc_category,
    m.merchant_risk_tier,
    m.merchant_country,
    w.account_risk_tier,
    w.avg_risk_score,
    w.max_risk_score,
    w.total_disputes        AS acct_total_disputes
FROM dbo.transactions t
JOIN dbo.customers c  ON t.account_id  = c.account_id
JOIN dbo.merchants m  ON t.merchant_id = m.merchant_id
JOIN dbo.vw_account_watchlist w ON t.account_id = w.account_id;