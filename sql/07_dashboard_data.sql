-- Prepare aggregated data for Data Studio dashboards

-- 1. Funnel dashboard data

CREATE OR REPLACE TABLE
    `your-project-id.analytics.dashboard_funnel` AS

WITH funnel_events AS (
    SELECT
        session_key,
        event_name,
        event_timestamp,
        device_category,
        country,
        first_user_source,
        first_user_medium
    FROM `your-project-id.analytics.events_base`
    WHERE event_name IN (
        'view_item',
        'add_to_cart',
        'begin_checkout',
        'purchase'
    )
),

step_1 AS (
    SELECT
        session_key,
        MIN(event_timestamp) AS view_item_ts,
        MAX(device_category) AS device_category,
        MAX(country) AS country,
        MAX(first_user_source) AS first_user_source,
        MAX(first_user_medium) AS first_user_medium
    FROM funnel_events
    WHERE event_name = 'view_item'
    GROUP BY session_key
),

step_2 AS (
    SELECT
        s.*,
        MIN(e.event_timestamp) AS add_to_cart_ts
    FROM step_1 s
    LEFT JOIN funnel_events e
        ON s.session_key = e.session_key
        AND e.event_name = 'add_to_cart'
        AND e.event_timestamp > s.view_item_ts
    GROUP BY ALL
),

step_3 AS (
    SELECT
        s.*,
        MIN(e.event_timestamp) AS begin_checkout_ts
    FROM step_2 s
    LEFT JOIN funnel_events e
        ON s.session_key = e.session_key
        AND e.event_name = 'begin_checkout'
        AND e.event_timestamp > s.add_to_cart_ts
    GROUP BY ALL
),

step_4 AS (
    SELECT
        s.*,
        MIN(e.event_timestamp) AS purchase_ts
    FROM step_3 s
    LEFT JOIN funnel_events e
        ON s.session_key = e.session_key
        AND e.event_name = 'purchase'
        AND e.event_timestamp > s.begin_checkout_ts
    GROUP BY ALL
)

SELECT
    device_category,
    country,
    first_user_source,
    first_user_medium,
    COUNT(*) AS view_item_sessions,
    COUNT(add_to_cart_ts) AS add_to_cart_sessions,
    COUNT(begin_checkout_ts) AS begin_checkout_sessions,
    COUNT(purchase_ts) AS purchase_sessions
FROM step_4
GROUP BY ALL;

-- 2. Retention dashboard data

CREATE OR REPLACE TABLE
    `your-project-id.analytics.dashboard_retention` AS
WITH user_cohorts AS (
    SELECT
        user_pseudo_id,
        MIN(event_date) AS first_visit_date,
        MIN(event_timestamp) AS first_visit_timestamp,
        DATE_TRUNC(MIN(event_date), WEEK(MONDAY)) AS cohort_week
    FROM `your-project-id.analytics.events_base`
    WHERE event_name = 'first_visit'
    GROUP BY user_pseudo_id
),
cohort_sizes AS (
    SELECT cohort_week, COUNT(*) AS cohort_size
    FROM user_cohorts
    WHERE cohort_week >= '2020-11-02'
    GROUP BY cohort_week
),
weekly_activity AS (
    SELECT DISTINCT
        c.user_pseudo_id,
        c.cohort_week,
        DATE_DIFF(e.event_date, c.cohort_week, WEEK(MONDAY)) AS week_number
    FROM `your-project-id.analytics.events_base` e
    JOIN user_cohorts c ON e.user_pseudo_id = c.user_pseudo_id
    WHERE e.event_date >= c.first_visit_date
        AND e.event_timestamp >= c.first_visit_timestamp
        AND c.cohort_week >= '2020-11-02'
),
retention AS (
    SELECT cohort_week, week_number, COUNT(*) AS active_users
    FROM weekly_activity
    GROUP BY cohort_week, week_number
),
cohort_grid AS (
    SELECT
        s.cohort_week,
        s.cohort_size,
        week_number,
        DATE_ADD(s.cohort_week, INTERVAL week_number WEEK) AS activity_week
    FROM cohort_sizes s
    CROSS JOIN UNNEST(GENERATE_ARRAY(0, 12)) AS week_number
),
final_retention AS (
    SELECT
        g.cohort_week,
        g.week_number,
        g.cohort_size,
        CASE
            WHEN DATE_ADD(g.activity_week, INTERVAL 6 DAY) <= DATE '2021-01-31'
            THEN COALESCE(r.active_users, 0)
        END AS active_users,
        CASE
            WHEN DATE_ADD(g.activity_week, INTERVAL 6 DAY) <= DATE '2021-01-31'
            THEN ROUND(100 * SAFE_DIVIDE(COALESCE(r.active_users, 0), g.cohort_size), 2)
        END AS retention_rate
    FROM cohort_grid g
    LEFT JOIN retention r
        ON g.cohort_week = r.cohort_week
        AND g.week_number = r.week_number
)
SELECT *
FROM final_retention
ORDER BY cohort_week, week_number;

-- 3. Marketing and revenue dashboard data

CREATE OR REPLACE TABLE
    `your-project-id.analytics.dashboard_marketing` AS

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

user_activity AS (
    SELECT
        user_pseudo_id,
        COUNT(DISTINCT session_id) AS sessions,
        COUNTIF(event_name = 'purchase') > 0 AS has_purchase
    FROM
        `your-project-id.analytics.events_base`
    GROUP BY
        user_pseudo_id
),

transactions AS (
    SELECT
        user_pseudo_id,
        transaction_id,
        MAX(purchase_revenue_usd) AS revenue
    FROM
        `your-project-id.analytics.events_base`
    WHERE
        event_name = 'purchase'
        AND transaction_id IS NOT NULL
        AND TRIM(transaction_id) NOT IN ('', '(not set)')
    GROUP BY
        user_pseudo_id,
        transaction_id
),

user_revenue AS (
    SELECT
        user_pseudo_id,
        COUNT(*) AS transactions,
        SUM(revenue) AS revenue
    FROM
        transactions
    GROUP BY
        user_pseudo_id
)

SELECT
    a.source,
    a.medium,
    COUNT(*) AS users,
    SUM(u.sessions) AS sessions,
    -- purchasers — кількість користувачів із відомим user_pseudo_id та подією purchase.
    -- valid_purchasers враховує лише користувачів із валідними транзакціями.
    COUNTIF(u.has_purchase) AS purchasers,
    COUNT(b.user_pseudo_id) AS valid_purchasers,
    COALESCE(SUM(b.transactions), 0) AS transactions,
    COALESCE(SUM(b.revenue), 0) AS revenue_usd
FROM
    user_acquisition AS a
LEFT JOIN
    user_activity AS u
    ON a.user_pseudo_id = u.user_pseudo_id
LEFT JOIN
    user_revenue AS b
    ON a.user_pseudo_id = b.user_pseudo_id
GROUP BY
    a.source,
    a.medium;