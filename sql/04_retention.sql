-- 04_retention.sql
-- Retention analysis for new users (first event comes from `diagnosis`).
-- Day N = [N*24h, (N+1)*24h) after the user's first event.
-- Metrics: D1 = any event on day 1; early return = any event on days 1-6;
--          W1 = any event on days 7-13. A user counts only if the data
--          covers the whole window (right censoring).
-- Data end (for right censoring) = global max timestamp 1575224337241.
-- Run: python scripts/run_sql.py --db data/ednet.db sql/04_retention.sql



-- Step 1: new users (one row per user)
CREATE TABLE IF NOT EXISTS new_users (
    user_id         TEXT  PRIMARY KEY,        
    first_ts        INTEGER  NOT NULL,       
    first_platform  TEXT  NOT NULL         
);

DELETE FROM new_users;

INSERT INTO new_users (user_id, first_ts, first_platform)
WITH ranked AS (
    SELECT user_id,
           source,
           timestamp,          
           platform,         
           ROW_NUMBER() OVER (PARTITION BY user_id
                              ORDER BY timestamp, event_id) AS rn
    FROM events                               
)
SELECT user_id,
       timestamp  AS first_ts,
       platform  AS first_platform
FROM ranked
WHERE rn=1 AND source='diagnosis';



-- Step 2: active days (one row per user per day with any event)
CREATE TABLE IF NOT EXISTS active_days (
    user_id  TEXT  NOT NULL,
    day_n    INTEGER  NOT NULL,
    PRIMARY KEY (user_id, day_n)
);

DELETE FROM active_days;

INSERT INTO active_days (user_id, day_n)
SELECT DISTINCT e.user_id,
       (e.timestamp - n.first_ts) / 86400000 AS day_n
FROM events AS e
JOIN new_users AS n
  ON e.user_id = n.user_id;

-- Step 3a: retention flags (one row per user)
CREATE TABLE IF NOT EXISTS user_flags (
    user_id       TEXT     PRIMARY KEY,
    d1            INTEGER  NOT NULL,
    early_return  INTEGER  NOT NULL,
    w1            INTEGER  NOT NULL
);

DELETE FROM user_flags;

INSERT INTO user_flags (user_id, d1, early_return, w1)
SELECT user_id,
       MAX(day_n=1) AS d1,
       MAX(day_n Between 1 AND 6) AS early_return,
       MAX(day_n Between 7 AND 13) AS w1
FROM active_days
GROUP BY user_id;

-- Step 3b
-- D1
SELECT COUNT(*)          AS n_users,
       1.0*sum(d1)/COUNT(*)     AS d1_rate
FROM user_flags AS f
JOIN new_users AS n
  ON f.user_id = n.user_id
WHERE n.first_ts + 2 * 86400000 <= 1575224337241;

--EARLY RETURN
SELECT COUNT(*)          AS n_users,
       1.0*sum(early_return)/COUNT(*)     AS early_rate
FROM user_flags AS f
JOIN new_users AS n
  ON f.user_id = n.user_id
WHERE n.first_ts + 7 * 86400000 <= 1575224337241;

--W1
SELECT COUNT(*)          AS n_users,
       1.0*sum(w1)/COUNT(*)     AS w1_rate
FROM user_flags AS f
JOIN new_users AS n
  ON f.user_id = n.user_id
WHERE n.first_ts + 14 * 86400000 <= 1575224337241;


-- Step 4a: day-0 behavior (one row per user)
-- started_study = 1 if, within 24 hours of the first event, the user had any
-- event from a study source other than `diagnosis` (e.g. `sprint`, `my_note`).
-- Payment, refund and coupon events have no source, so they do not count.
CREATE TABLE IF NOT EXISTS day0_behavior (
    user_id        TEXT     PRIMARY KEY,
    started_study  INTEGER  NOT NULL
);

DELETE FROM day0_behavior;

INSERT INTO day0_behavior (user_id, started_study)
SELECT n.user_id,
       MAX(e.source IS NOT NULL AND e.source <> 'diagnosis') AS started_study
FROM new_users AS n
JOIN events AS e
  ON e.user_id = n.user_id
WHERE e.timestamp < n.first_ts + 86400000
GROUP BY n.user_id;


-- Step 4b: retention by day-0 behavior (long format, for dashboards)
-- Each metric keeps its own right-censoring rule, so each row has its own
-- denominator (n_users).
CREATE TABLE IF NOT EXISTS retention_summary (
    segment       TEXT     NOT NULL,
    metric_order  INTEGER  NOT NULL,
    metric        TEXT     NOT NULL,
    n_users       INTEGER  NOT NULL,
    n_retained    INTEGER  NOT NULL,
    rate          REAL     NOT NULL,
    PRIMARY KEY (segment, metric)
);

DELETE FROM retention_summary;

INSERT INTO retention_summary (segment, metric_order, metric, n_users, n_retained, rate)
WITH base AS (
    SELECT f.user_id, n.first_ts, f.d1, f.early_return, f.w1,
           CASE WHEN b.started_study = 1 THEN 'Started study on day 0'
                ELSE 'Diagnosis only on day 0' END AS segment
    FROM user_flags AS f
    JOIN new_users AS n
      ON n.user_id = f.user_id
    JOIN day0_behavior AS b
      ON b.user_id = f.user_id
),
segmented AS (
    SELECT 'All new users' AS segment, first_ts, d1, early_return, w1 FROM base
    UNION ALL
    SELECT segment, first_ts, d1, early_return, w1 FROM base
),
long AS (
    SELECT segment, 1 AS metric_order, 'D1 (day 1)' AS metric,
           2 AS days_needed, d1 AS retained, first_ts
    FROM segmented
    UNION ALL
    SELECT segment, 2, 'Early return (days 1-6)', 7, early_return, first_ts
    FROM segmented
    UNION ALL
    SELECT segment, 3, 'W1 (days 7-13)', 14, w1, first_ts
    FROM segmented
)
SELECT segment, metric_order, metric,
       COUNT(*)                     AS n_users,
       SUM(retained)                AS n_retained,
       1.0 * SUM(retained) / COUNT(*) AS rate
FROM long
WHERE first_ts + days_needed * 86400000 <= 1575224337241
GROUP BY segment, metric_order, metric;


-- Step 4c: share of new users active on each day 1-30 (retention curve)
-- A user counts for day N only if the data covers the whole of day N.
CREATE TABLE IF NOT EXISTS daily_active (
    segment   TEXT     NOT NULL,
    day_n     INTEGER  NOT NULL,
    n_users   INTEGER  NOT NULL,
    n_active  INTEGER  NOT NULL,
    share     REAL     NOT NULL,
    PRIMARY KEY (segment, day_n)
);

DELETE FROM daily_active;

INSERT INTO daily_active (segment, day_n, n_users, n_active, share)
WITH RECURSIVE days (day_n) AS (
    SELECT 1
    UNION ALL
    SELECT day_n + 1 FROM days WHERE day_n < 30
),
users AS (
    SELECT n.user_id, n.first_ts,
           CASE WHEN b.started_study = 1 THEN 'Started study on day 0'
                ELSE 'Diagnosis only on day 0' END AS segment
    FROM new_users AS n
    JOIN day0_behavior AS b
      ON b.user_id = n.user_id
),
segmented AS (
    SELECT user_id, first_ts, 'All new users' AS segment FROM users
    UNION ALL
    SELECT user_id, first_ts, segment FROM users
)
SELECT s.segment, d.day_n,
       COUNT(*)                         AS n_users,
       COUNT(a.user_id)                 AS n_active,
       1.0 * COUNT(a.user_id) / COUNT(*) AS share
FROM segmented AS s
CROSS JOIN days AS d
LEFT JOIN active_days AS a
  ON a.user_id = s.user_id
 AND a.day_n = d.day_n
WHERE s.first_ts + (d.day_n + 1) * 86400000 <= 1575224337241
GROUP BY s.segment, d.day_n;


-- Step 4d: one row per new user, for dashboard measures (DAX / calculated fields)
-- eligible_* = 1 if the data covers that metric's whole window.
DROP VIEW IF EXISTS user_retention;

CREATE VIEW user_retention AS
SELECT n.user_id,
       n.first_platform,
       b.started_study,
       f.d1,
       f.early_return,
       f.w1,
       n.first_ts + 2  * 86400000 <= 1575224337241 AS eligible_d1,
       n.first_ts + 7  * 86400000 <= 1575224337241 AS eligible_early_return,
       n.first_ts + 14 * 86400000 <= 1575224337241 AS eligible_w1
FROM new_users AS n
JOIN user_flags AS f
  ON f.user_id = n.user_id
JOIN day0_behavior AS b
  ON b.user_id = n.user_id;
