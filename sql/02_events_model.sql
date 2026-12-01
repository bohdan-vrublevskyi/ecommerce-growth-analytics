-- Create event-level analytical table

CREATE OR REPLACE TABLE
    `your-project-id.analytics.events_base`
CLUSTER BY event_name, user_pseudo_id
AS

WITH extracted_events AS (
    SELECT
        PARSE_DATE('%Y%m%d', event_date) AS event_date,
        event_timestamp,
        TIMESTAMP_MICROS(event_timestamp) AS event_time,
        event_name,

        user_pseudo_id,
        TIMESTAMP_MICROS(user_first_touch_timestamp)
            AS user_first_touch_time,

        -- Session parameters
        (SELECT ep.value.int_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'ga_session_id') AS session_id,

        (SELECT ep.value.int_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'ga_session_number') AS session_number,

        -- Device and geography
        device.category AS device_category,
        device.operating_system AS operating_system,
        geo.country AS country,

        -- First-user acquisition
        traffic_source.source AS first_user_source,
        traffic_source.medium AS first_user_medium,
        traffic_source.name AS first_user_campaign,

        -- Event-level acquisition parameters
        (SELECT ep.value.string_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'source') AS event_source,

        (SELECT ep.value.string_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'medium') AS event_medium,

        (SELECT ep.value.string_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'campaign') AS event_campaign,

        -- Page parameters
        (SELECT ep.value.string_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'page_location') AS page_location,

        (SELECT ep.value.string_value
         FROM UNNEST(event_params) AS ep
         WHERE ep.key = 'page_title') AS page_title,

        -- E-commerce
        ecommerce.transaction_id AS transaction_id,
        ecommerce.purchase_revenue_in_usd AS purchase_revenue_usd,
        ecommerce.total_item_quantity AS total_item_quantity

    FROM
        `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
    WHERE
        _TABLE_SUFFIX BETWEEN '20201101' AND '20210131'
)

SELECT
    *,
    CONCAT(
        user_pseudo_id, '_',
        CAST(session_id AS STRING)
    ) AS session_key

FROM extracted_events;