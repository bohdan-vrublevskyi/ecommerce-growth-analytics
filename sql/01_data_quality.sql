-- 1. Initial event inventory

SELECT
    event_name,
    COUNT(*) AS event_count,
    COUNT(DISTINCT user_pseudo_id) AS user_count
FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE
    _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
GROUP BY
    event_name
ORDER BY
    event_count DESC;

-- 2. User identifier coverage

SELECT
    COUNT(*) AS total_events,

    COUNT(user_id) AS events_with_user_id,
    COUNTIF(user_id IS NULL) AS events_without_user_id,
    COUNT(DISTINCT user_id) AS distinct_user_ids,

    COUNT(user_pseudo_id) AS events_with_pseudo_id,
    COUNTIF(user_pseudo_id IS NULL) AS events_without_pseudo_id,
    COUNT(DISTINCT user_pseudo_id) AS distinct_pseudo_ids,

    ROUND(
        100 * SAFE_DIVIDE(COUNT(user_id), COUNT(*)),
        2
    ) AS user_id_coverage_pct,

    ROUND(
        100 * SAFE_DIVIDE(COUNT(user_pseudo_id), COUNT(*)),
        2
    ) AS pseudo_id_coverage_pct

FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE
    _TABLE_SUFFIX BETWEEN '20201101' AND '20210131';

-- 3. Session identifier coverage and uniqueness

WITH sessions AS (
    SELECT
        user_pseudo_id,
        event_name,

        (SELECT ep.value.int_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'ga_session_id') AS session_id

    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
)

SELECT
    COUNT(*) AS total_events,
    COUNT(session_id) AS events_with_session_id,
    COUNTIF(session_id IS NULL) AS events_without_session_id,

    ROUND(
        100 * SAFE_DIVIDE(COUNT(session_id), COUNT(*)),
        2
    ) AS session_id_coverage_pct,

    COUNT(DISTINCT session_id) AS distinct_session_ids,

    COUNT(DISTINCT CONCAT(
        user_pseudo_id, '_', CAST(session_id AS STRING)
    )) AS distinct_user_sessions,

    COUNTIF(event_name = 'session_start') AS session_start_events

FROM sessions;

-- 4. Transaction identifier coverage and uniqueness

SELECT
    COUNT(*) AS purchase_events,

    COUNT(ecommerce.transaction_id) AS purchases_with_transaction_id,

    COUNTIF(
        ecommerce.transaction_id IS NULL
    ) AS purchases_without_transaction_id,

    COUNTIF(
        TRIM(ecommerce.transaction_id) = ''
    ) AS purchases_with_empty_id,

    COUNTIF(
        ecommerce.transaction_id = '(not set)'
    ) AS purchases_with_not_set_id,

    COUNT(DISTINCT ecommerce.transaction_id)
        AS distinct_transaction_ids,

    COUNT(DISTINCT user_pseudo_id)
        AS distinct_purchasers,

    ROUND(
        100 * SAFE_DIVIDE(
            COUNT(ecommerce.transaction_id),
            COUNT(*)
        ),
        2
    ) AS transaction_id_coverage_pct

FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE
    _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase';

-- 5. Investigate repeated transaction identifiers

SELECT
    ecommerce.transaction_id AS transaction_id,
    COUNT(*) AS purchase_events,
    COUNT(DISTINCT user_pseudo_id) AS distinct_users,
    COUNT(DISTINCT event_timestamp) AS distinct_timestamps,
    COUNT(DISTINCT ecommerce.purchase_revenue_in_usd)
        AS distinct_revenue_values,
    MIN(ecommerce.purchase_revenue_in_usd) AS min_revenue,
    MAX(ecommerce.purchase_revenue_in_usd) AS max_revenue
FROM
    `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE
    _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
    AND event_name = 'purchase'
    AND ecommerce.transaction_id IS NOT NULL
    AND TRIM(ecommerce.transaction_id) NOT IN ('', '(not set)')
GROUP BY
    transaction_id
HAVING
    COUNT(*) > 1
ORDER BY
    purchase_events DESC,
    transaction_id;

-- 6. Evaluate composite transaction key

WITH purchases AS (
    SELECT
        user_pseudo_id,
        ecommerce.transaction_id AS transaction_id,
        ecommerce.purchase_revenue_in_usd AS revenue
    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
        AND event_name = 'purchase'
        AND ecommerce.transaction_id IS NOT NULL
        AND TRIM(ecommerce.transaction_id) NOT IN ('', '(not set)')
),

transaction_groups AS (
    SELECT
        user_pseudo_id,
        transaction_id,
        COUNT(*) AS purchase_events,
        COUNT(DISTINCT revenue) AS revenue_values,
        COUNTIF(revenue IS NULL) AS missing_revenue_events
    FROM purchases
    GROUP BY
        user_pseudo_id,
        transaction_id
)

SELECT
    SUM(purchase_events) AS total_purchase_events,
    COUNT(DISTINCT transaction_id) AS distinct_transaction_ids,
    COUNT(*) AS distinct_composite_keys,

    COUNTIF(purchase_events > 1) AS repeated_composite_keys,
    SUM(purchase_events - 1) AS excess_purchase_events,

    COUNTIF(
        purchase_events > 1
        AND revenue_values = 1
        AND missing_revenue_events = 0
    ) AS repeated_keys_same_revenue,

    COUNTIF(
        purchase_events > 1 AND revenue_values > 1
    ) AS repeated_keys_different_revenue,

    COUNTIF(
        purchase_events > 1 AND missing_revenue_events > 0
    ) AS repeated_keys_missing_revenue

FROM transaction_groups;

-- 7. Check missing and invalid core event fields

WITH events AS (
    SELECT
        event_date,
        event_timestamp,
        event_name,
        user_pseudo_id,

        (SELECT ep.value.int_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'ga_session_id') AS session_id,

        _TABLE_SUFFIX AS table_date

    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
)

SELECT
    COUNT(*) AS total_events,

    COUNTIF(
        user_pseudo_id IS NULL
        OR LOWER(TRIM(user_pseudo_id)) IN ('', '(not set)')
    ) AS invalid_user_ids,

    COUNTIF(
        session_id IS NULL OR session_id <= 0
    ) AS invalid_session_ids,

    COUNTIF(
        event_name IS NULL
        OR LOWER(TRIM(event_name)) IN ('', '(not set)')
    ) AS invalid_event_names,

    COUNTIF(
        event_timestamp IS NULL OR event_timestamp <= 0
    ) AS invalid_timestamps,

    COUNTIF(
        SAFE.PARSE_DATE('%Y%m%d', event_date) IS NULL
    ) AS invalid_event_dates,

    COUNTIF(
        event_date != table_date
    ) AS date_mismatches

FROM events;

-- 8. Detect potential duplicate events

WITH events AS (
    SELECT
        user_pseudo_id,
        event_name,
        event_timestamp,

        (SELECT ep.value.int_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'ga_session_id') AS session_id

    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
),

event_groups AS (
    SELECT
        user_pseudo_id,
        session_id,
        event_name,
        event_timestamp,
        COUNT(*) AS event_count
    FROM events
    GROUP BY
        user_pseudo_id,
        session_id,
        event_name,
        event_timestamp
)

SELECT
    event_name,
    SUM(event_count) AS total_events,
    COUNT(*) AS distinct_event_keys,
    COUNTIF(event_count > 1) AS repeated_event_keys,
    SUM(event_count - 1) AS excess_events,

    ROUND(
        100 * SAFE_DIVIDE(
            SUM(event_count - 1),
            SUM(event_count)
        ),
        4
    ) AS excess_events_pct

FROM event_groups
GROUP BY event_name
ORDER BY excess_events DESC;

-- 9. Check session consistency

WITH events AS (
    SELECT
        user_pseudo_id,
        event_name,

        (SELECT ep.value.int_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'ga_session_id') AS session_id

    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
),

sessions AS (
    SELECT
        user_pseudo_id,
        session_id,
        COUNT(*) AS event_count,
        COUNTIF(event_name = 'session_start') AS start_count
    FROM events
    GROUP BY
        user_pseudo_id,
        session_id
)

SELECT
    COUNT(*) AS total_sessions,

    COUNTIF(start_count = 0) AS sessions_without_start,
    COUNTIF(start_count = 1) AS sessions_with_one_start,
    COUNTIF(start_count > 1) AS sessions_with_multiple_starts,

    COUNTIF(event_count = 1) AS single_event_sessions,

    SUM(start_count) AS total_session_start_events,

    SUM(GREATEST(start_count - 1, 0)) AS excess_start_events

FROM sessions;

-- 10. Check purchase revenue quality

WITH purchases AS (
    SELECT
        ecommerce.purchase_revenue_in_usd AS revenue
    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
        AND event_name = 'purchase'
)

SELECT
    COUNT(*) AS purchase_events,
    COUNT(revenue) AS events_with_revenue,
    COUNTIF(revenue IS NULL) AS missing_revenue,
    COUNTIF(revenue = 0) AS zero_revenue,
    COUNTIF(revenue < 0) AS negative_revenue,
    COUNTIF(revenue > 0) AS positive_revenue,

    ROUND(MIN(revenue), 2) AS min_revenue,
    ROUND(MAX(revenue), 2) AS max_revenue,
    ROUND(AVG(revenue), 2) AS avg_revenue,

    APPROX_QUANTILES(revenue, 100)[OFFSET(50)] AS p50,
    APPROX_QUANTILES(revenue, 100)[OFFSET(95)] AS p95,
    APPROX_QUANTILES(revenue, 100)[OFFSET(99)] AS p99,

    ROUND(SUM(revenue), 2) AS raw_total_revenue

FROM purchases;