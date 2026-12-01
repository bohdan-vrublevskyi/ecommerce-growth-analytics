-- Запускати скрипт цілком через залежність від тимчасових таблиць.
-- Strict funnel
-- Для кожної сесії беремо перший view_item, а для кожного наступного кроку —
-- найранішу подію, що відбулася строго після попереднього кроку.

CREATE TEMP TABLE strict_funnel AS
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

SELECT *
FROM step_4;

-- Overall funnel

WITH funnel_counts AS (
    SELECT
        COUNT(*) AS view_item_sessions,
        COUNT(add_to_cart_ts) AS add_to_cart_sessions,
        COUNT(begin_checkout_ts) AS begin_checkout_sessions,
        COUNT(purchase_ts) AS purchase_sessions
    FROM _SESSION.strict_funnel
),

funnel_steps AS (
    SELECT
        1 AS step_number,
        'view_item' AS step_name,
        view_item_sessions AS sessions
    FROM funnel_counts

    UNION ALL

    SELECT 2, 'add_to_cart', add_to_cart_sessions
    FROM funnel_counts

    UNION ALL

    SELECT 3, 'begin_checkout', begin_checkout_sessions
    FROM funnel_counts

    UNION ALL

    SELECT 4, 'purchase', purchase_sessions
    FROM funnel_counts
),

funnel_metrics AS (
    SELECT
        *,
        LAG(sessions) OVER (ORDER BY step_number) AS previous_sessions,
        FIRST_VALUE(sessions) OVER (ORDER BY step_number) AS initial_sessions
    FROM funnel_steps
)

SELECT
    step_number,
    step_name,
    sessions,
    ROUND(100 * SAFE_DIVIDE(sessions, previous_sessions), 2)
        AS step_conversion_rate,
    ROUND(100 * SAFE_DIVIDE(sessions, initial_sessions), 2)
        AS overall_conversion_rate,
    previous_sessions - sessions AS drop_off_count,
    ROUND(100 * SAFE_DIVIDE(previous_sessions - sessions, previous_sessions), 2)
        AS drop_off_rate
FROM funnel_metrics
ORDER BY step_number;

-- Device breakdown

WITH device_funnel AS (
    SELECT
        device_category,
        COUNT(*) AS view_item_sessions,
        COUNT(add_to_cart_ts) AS add_to_cart_sessions,
        COUNT(begin_checkout_ts) AS begin_checkout_sessions,
        COUNT(purchase_ts) AS purchase_sessions
    FROM _SESSION.strict_funnel
    GROUP BY device_category
)

SELECT
    *,
    ROUND(100 * SAFE_DIVIDE(
        add_to_cart_sessions, view_item_sessions
    ), 2) AS view_to_cart_cr,

    ROUND(100 * SAFE_DIVIDE(
        begin_checkout_sessions, add_to_cart_sessions
    ), 2) AS cart_to_checkout_cr,

    ROUND(100 * SAFE_DIVIDE(
        purchase_sessions, begin_checkout_sessions
    ), 2) AS checkout_to_purchase_cr,

    ROUND(100 * SAFE_DIVIDE(
        purchase_sessions, view_item_sessions
    ), 2) AS overall_purchase_cr

FROM device_funnel
ORDER BY view_item_sessions DESC;

-- Country breakdown

WITH country_funnel AS (
    SELECT
        country,
        COUNT(*) AS view_item_sessions,
        COUNT(add_to_cart_ts) AS add_to_cart_sessions,
        COUNT(begin_checkout_ts) AS begin_checkout_sessions,
        COUNT(purchase_ts) AS purchase_sessions
    FROM _SESSION.strict_funnel
    GROUP BY country
)

SELECT
    *,
    ROUND(100 * SAFE_DIVIDE(
        add_to_cart_sessions, view_item_sessions
    ), 2) AS view_to_cart_cr,

    ROUND(100 * SAFE_DIVIDE(
        begin_checkout_sessions, add_to_cart_sessions
    ), 2) AS cart_to_checkout_cr,

    ROUND(100 * SAFE_DIVIDE(
        purchase_sessions, begin_checkout_sessions
    ), 2) AS checkout_to_purchase_cr,

    ROUND(100 * SAFE_DIVIDE(
        purchase_sessions, view_item_sessions
    ), 2) AS overall_purchase_cr

FROM country_funnel
ORDER BY view_item_sessions DESC;

-- Acquisition breakdown

WITH acquisition_funnel AS (
    SELECT
        first_user_source,
        first_user_medium,
        COUNT(*) AS view_item_sessions,
        COUNT(add_to_cart_ts) AS add_to_cart_sessions,
        COUNT(begin_checkout_ts) AS begin_checkout_sessions,
        COUNT(purchase_ts) AS purchase_sessions
    FROM _SESSION.strict_funnel
    GROUP BY first_user_source, first_user_medium
)

SELECT
    *,
    ROUND(100 * SAFE_DIVIDE(
        add_to_cart_sessions, view_item_sessions
    ), 2) AS view_to_cart_cr,

    ROUND(100 * SAFE_DIVIDE(
        begin_checkout_sessions, add_to_cart_sessions
    ), 2) AS cart_to_checkout_cr,

    ROUND(100 * SAFE_DIVIDE(
        purchase_sessions, begin_checkout_sessions
    ), 2) AS checkout_to_purchase_cr,

    ROUND(100 * SAFE_DIVIDE(
        purchase_sessions, view_item_sessions
    ), 2) AS overall_purchase_cr

FROM acquisition_funnel
ORDER BY view_item_sessions DESC;

-- Sensitivity analysis
-- Для переходу view_item → add_to_cart допускаємо однакові часові мітки.
-- Для наступних переходів зберігаємо суворий хронологічний порядок.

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
        AND e.event_timestamp >= s.view_item_ts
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
    COUNT(*) AS view_item_sessions,
    COUNT(add_to_cart_ts) AS add_to_cart_sessions,
    COUNT(begin_checkout_ts) AS begin_checkout_sessions,
    COUNT(purchase_ts) AS purchase_sessions,
    ROUND(100 * SAFE_DIVIDE(
        COUNT(purchase_ts), COUNT(*)
    ), 2) AS overall_purchase_cr
FROM step_4;