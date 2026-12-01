-- Запускати скрипт цілком через залежність від тимчасових таблиць.
-- Cohort retention
-- Для повного тижня без активності повертаємо 0. Для тижня, який виходить за межі
-- періоду спостереження, залишаємо NULL, щоб він не потрапив до зваженого розрахунку.

CREATE TEMP TABLE cohort_retention AS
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
FROM final_retention;

-- 1. Weekly cohort retention matrix

SELECT *
FROM _SESSION.cohort_retention
ORDER BY cohort_week, week_number;

-- 2. Weighted retention — all eligible cohorts

SELECT
    week_number,
    COUNT(*) AS eligible_cohorts,
    SUM(cohort_size) AS eligible_users,
    SUM(active_users) AS returned_users,
    ROUND(100 * SAFE_DIVIDE(SUM(active_users), SUM(cohort_size)), 2) AS weighted_retention_rate
FROM _SESSION.cohort_retention
WHERE week_number IN (1, 2, 4)
    AND retention_rate IS NOT NULL
GROUP BY week_number
ORDER BY week_number;

-- 3. Weighted retention — fixed cohort population

SELECT
    week_number,
    COUNT(*) AS eligible_cohorts,
    SUM(cohort_size) AS eligible_users,
    SUM(active_users) AS returned_users,
    ROUND(100 * SAFE_DIVIDE(SUM(active_users), SUM(cohort_size)), 2) AS weighted_retention_rate
FROM _SESSION.cohort_retention
WHERE week_number IN (1, 2, 4)
    AND retention_rate IS NOT NULL
    AND cohort_week <= DATE '2020-12-28'
GROUP BY week_number
ORDER BY week_number;

-- 4. Single-session vs multi-session users

WITH user_activity AS (
    SELECT
        user_pseudo_id,
        COUNT(DISTINCT session_key) AS sessions,
        COUNTIF(event_name = 'first_visit') > 0 AS has_first_visit,
        COUNTIF(event_name = 'purchase') > 0 AS is_purchaser
    FROM `your-project-id.analytics.events_base`
    GROUP BY user_pseudo_id
)
SELECT
    CASE
        WHEN sessions = 0 THEN 'No identified sessions'
        WHEN sessions = 1 THEN 'Single-session'
        WHEN sessions >= 2 THEN 'Multi-session'
    END AS user_segment,
    COUNT(*) AS users,
    COUNTIF(has_first_visit) AS users_with_first_visit,
    COUNTIF(NOT has_first_visit) AS users_without_first_visit,
    SUM(sessions) AS total_sessions,
    ROUND(AVG(sessions), 2) AS avg_sessions_per_user,
    COUNTIF(is_purchaser) AS purchasers,
    ROUND(100 * SAFE_DIVIDE(COUNTIF(is_purchaser), COUNT(*)), 2) AS purchase_conversion_rate
FROM user_activity
GROUP BY user_segment
ORDER BY users DESC;

-- 5. Repeat purchase analysis

WITH user_purchases AS (
    SELECT user_pseudo_id, COUNT(DISTINCT transaction_id) AS purchases
    FROM `your-project-id.analytics.events_base`
    WHERE event_name = 'purchase'
        AND transaction_id IS NOT NULL
        AND TRIM(transaction_id) NOT IN ('', '(not set)')
    GROUP BY user_pseudo_id
)
SELECT
    COUNT(*) AS total_purchasers,
    SUM(purchases) AS total_transactions,
    COUNTIF(purchases = 1) AS one_time_purchasers,
    COUNTIF(purchases >= 2) AS repeat_purchasers,
    ROUND(AVG(purchases), 2) AS avg_purchases_per_user,
    ROUND(100 * SAFE_DIVIDE(COUNTIF(purchases >= 2), COUNT(*)), 2) AS repeat_purchase_rate
FROM user_purchases;
