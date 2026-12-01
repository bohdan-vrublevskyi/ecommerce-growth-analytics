-- Запускати скрипт цілком через залежність від тимчасових таблиць.

-- 1. Revenue quality audit

WITH classified AS (
    SELECT
        user_pseudo_id,
        purchase_revenue_usd AS revenue,
        CASE
            WHEN transaction_id IS NULL THEN 'Missing ID'
            WHEN TRIM(transaction_id) = '' THEN 'Empty ID'
            WHEN TRIM(transaction_id) = '(not set)' THEN 'Not set'
            ELSE 'Valid ID'
        END AS id_status
    FROM `your-project-id.analytics.events_base`
    WHERE event_name = 'purchase'
)
SELECT
    id_status,
    COUNT(*) AS purchase_events,
    COUNT(DISTINCT user_pseudo_id) AS purchasers,
    COUNTIF(revenue = 0) AS zero_revenue_events,
    ROUND(SUM(revenue), 2) AS raw_revenue_usd,
    ROUND(100 * SAFE_DIVIDE(SUM(revenue), SUM(SUM(revenue)) OVER ()), 2) AS revenue_share_pct
FROM classified
GROUP BY id_status
ORDER BY purchase_events DESC;

-- Valid transactions
-- TRIM застосовуємо лише для валідації ID. Дедуплікуємо за парою
-- (user_pseudo_id, transaction_id) з оригінальним ID і беремо максимальну виручку.

CREATE TEMP TABLE valid_transactions AS
SELECT
    user_pseudo_id,
    transaction_id,
    COUNT(*) AS purchase_events,
    SUM(purchase_revenue_usd) AS raw_revenue,
    MAX(purchase_revenue_usd) AS transaction_revenue
FROM `your-project-id.analytics.events_base`
WHERE event_name = 'purchase'
    AND transaction_id IS NOT NULL
    AND TRIM(transaction_id) NOT IN ('', '(not set)')
GROUP BY user_pseudo_id, transaction_id;

-- 2. Transaction deduplication and revenue reconciliation

SELECT
    SUM(purchase_events) AS raw_purchase_events,
    COUNT(*) AS unique_transactions,
    COUNTIF(purchase_events > 1) AS duplicated_transactions,
    SUM(purchase_events - 1) AS excess_purchase_events,
    ROUND(SUM(raw_revenue), 2) AS raw_revenue_usd,
    ROUND(SUM(transaction_revenue), 2) AS deduplicated_revenue_usd,
    ROUND(
        SUM(raw_revenue) - SUM(transaction_revenue), 2
    ) AS duplicate_revenue_usd,
    ROUND(
        100 * SAFE_DIVIDE(
            SUM(raw_revenue) - SUM(transaction_revenue),
            SUM(raw_revenue)
        ), 2
    ) AS duplicate_revenue_pct
FROM
    _SESSION.valid_transactions;

-- 3. Overall revenue metrics based on valid transactions
-- purchasers — кількість користувачів із відомим user_pseudo_id та подією purchase.
-- Для ARPPU враховуємо лише користувачів із валідними транзакціями.

WITH audience AS (
    SELECT
        COUNT(DISTINCT user_pseudo_id) AS users,
        COUNT(DISTINCT CASE
            WHEN event_name = 'purchase'
            THEN user_pseudo_id
        END) AS purchasers
    FROM
        `your-project-id.analytics.events_base`
)

SELECT
    a.users,
    a.purchasers,
    COUNT(DISTINCT t.user_pseudo_id) AS valid_purchasers,
    COUNT(*) AS transactions,
    ROUND(SUM(t.transaction_revenue), 2) AS revenue_usd,
    ROUND(
        SAFE_DIVIDE(SUM(t.transaction_revenue), COUNT(*)), 2
    ) AS aov_usd,
    ROUND(
        SAFE_DIVIDE(SUM(t.transaction_revenue), a.users), 2
    ) AS arpu_usd,
    ROUND(
        SAFE_DIVIDE(
            SUM(t.transaction_revenue),
            COUNT(DISTINCT t.user_pseudo_id)
        ), 2
    ) AS arppu_usd
FROM
    _SESSION.valid_transactions AS t
CROSS JOIN
    audience AS a
GROUP BY
    a.users,
    a.purchasers;

-- 4. Revenue performance by first observed acquisition channel

WITH user_acquisition AS (
    SELECT
        user_pseudo_id,
        first_user_source AS source,
        first_user_medium AS medium
    FROM
        `your-project-id.analytics.events_base`
    QUALIFY
        ROW_NUMBER() OVER (
            PARTITION BY user_pseudo_id
            ORDER BY event_timestamp
        ) = 1
),

user_revenue AS (
    SELECT
        user_pseudo_id,
        COUNT(*) AS transactions,
        SUM(transaction_revenue) AS revenue
    FROM
        _SESSION.valid_transactions
    GROUP BY
        user_pseudo_id
)

SELECT
    a.source,
    a.medium,
    COUNT(*) AS users,
    COUNT(b.user_pseudo_id) AS valid_purchasers,
    COALESCE(SUM(b.transactions), 0) AS transactions,
    ROUND(COALESCE(SUM(b.revenue), 0), 2) AS revenue_usd,
    ROUND(
        100 * SAFE_DIVIDE(
            COALESCE(SUM(b.revenue), 0),
            SUM(SUM(b.revenue)) OVER ()
        ), 2
    ) AS revenue_share_pct,
    ROUND(
        SAFE_DIVIDE(
            SUM(b.revenue),
            SUM(b.transactions)
        ), 2
    ) AS aov_usd,
    ROUND(
        SAFE_DIVIDE(
            COALESCE(SUM(b.revenue), 0),
            COUNT(*)
        ), 2
    ) AS arpu_usd,
    ROUND(
        SAFE_DIVIDE(
            SUM(b.revenue),
            COUNT(b.user_pseudo_id)
        ), 2
    ) AS arppu_usd
FROM
    user_acquisition AS a
LEFT JOIN
    user_revenue AS b
    ON a.user_pseudo_id = b.user_pseudo_id
GROUP BY
    a.source,
    a.medium
ORDER BY
    revenue_usd DESC;