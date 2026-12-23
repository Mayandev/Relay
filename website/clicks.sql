SELECT
    blob1 AS action,
    blob2 AS language,
    SUM(_sample_interval) AS clicks
FROM relay_events
WHERE timestamp >= NOW() - INTERVAL '7' DAY
GROUP BY blob1, blob2
ORDER BY clicks DESC
FORMAT JSON
