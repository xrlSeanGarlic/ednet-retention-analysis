
-- 03_quality_checks.sql
-- Check 1a: (user_id, timestamp) groups with more than one event
SELECT user_id, timestamp, COUNT(*) AS n
FROM events
GROUP BY user_id, timestamp
having COUNT(*) > 1
ORDER BY n DESC
LIMIT 10;





-- Check 1b: what are the events in one extreme group?

SELECT action_type, item_id, COUNT(*) AS n
FROM events
WHERE user_id = 'u2905' and timestamp=1567757719640
GROUP BY action_type, item_id
ORDER BY n DESC;


-- Check (average vs max)
WITH per_user AS (
    SELECT user_id, COUNT(*) AS n_events
    FROM events
    GROUP BY user_id
)
SELECT AVG(n_events) AS avg_events, MAX(n_events) AS max_events
FROM per_user;

-- Check 1c: how common are exact duplicate rows?
WITH found_duplicates AS (
    SELECT user_id,timestamp,action_type,item_id,cursor_time,source,user_answer,platform, COUNT(*) AS n
    FROM events
    GROUP BY user_id,timestamp,action_type,item_id,cursor_time,source,user_answer,platform
    HAVING COUNT(*) > 1
)
SELECT COUNT(*) as groups, SUM(N) as n_dupli, SUM(N-1) as extra_dupli, COUNT(DISTINCT user_id) as numf_uders

FROM found_duplicates;

-- Check 1d: exact duplicates by action_type
WITH found_duplicates AS (
    SELECT user_id,timestamp,action_type,item_id,cursor_time,source,user_answer,platform, COUNT(*) AS n
    FROM events
    GROUP BY user_id,timestamp,action_type,item_id,cursor_time,source,user_answer,platform
    HAVING COUNT(*) > 1
)
SELECT  action_type, count(*) as n_groups, sum(n-1) as extra_dupli
FROM found_duplicates
GROUP BY action_type
ORDER BY extra_dupli DESC

;


-- Check 2a: answers recorded before the question's deployed_at
SELECT count(*) AS n_answers,
       sum(e.timestamp < q.deployed_at) AS n_before_deploy,
       1.0 * sum(e.timestamp < q.deployed_at)/ count(*) AS share_before
FROM events e
JOIN questions q ON e.item_id = q.question_id
WHERE e.action_type='respond'
  AND q.deployed_at IS NOT NULL;




-- Check 2b: events by hour of day (uniform shift keeps a clear daily cycle)
SELECT strftime('%H', e.timestamp / 1000, 'unixepoch') AS hour,
       count(*) AS n
FROM events e
GROUP BY hour
ORDER BY hour ASC;


-- Check 3a: source of each user's first event (left censoring / new-user rule)
WITH ranked AS (
    SELECT user_id,
           source,
           ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY timestamp, event_id ) AS rn
    FROM events
)
SELECT source, count(*) AS n_users
FROM ranked
WHERE rn=1
GROUP BY source
ORDER BY n_users DESC;













