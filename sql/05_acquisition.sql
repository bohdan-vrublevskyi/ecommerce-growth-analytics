-- Acquisition performance by first observed source and medium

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
        COUNT(DISTINCT session_key) AS sessions,
        MAX(
            CASE WHEN event_name = 'purchase'
                THEN 1 ELSE 0
            END
        ) AS is_purchaser
    FROM
        `your-project-id.analytics.events_base`
    GROUP BY
        user_pseudo_id
)

SELECT
    a.source,
    a.medium,
    COUNT(*) AS users,
    ROUND(
        100 * SAFE_DIVIDE(
            COUNT(*),
            SUM(COUNT(*)) OVER ()
        ), 2
    ) AS user_share_pct,
    SUM(b.sessions) AS sessions,
    ROUND(
        SAFE_DIVIDE(SUM(b.sessions), COUNT(*)), 2
    ) AS sessions_per_user,
    SUM(b.is_purchaser) AS purchasers,
    ROUND(
        100 * SAFE_DIVIDE(
            SUM(b.is_purchaser), COUNT(*)
        ), 2
    ) AS purchase_cr_pct
FROM
    user_acquisition AS a
JOIN
    user_activity AS b
    ON a.user_pseudo_id = b.user_pseudo_id
GROUP BY
    a.source,
    a.medium
ORDER BY
    users DESC;