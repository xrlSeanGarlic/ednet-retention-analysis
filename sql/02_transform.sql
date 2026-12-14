-- 02_transform.sql
-- Copy data from the raw_* staging tables (all TEXT, loaded by scripts/load_raw.py)
-- into the typed tables created by 01_schema.sql.
--
-- Rules
--   * Numbers stored as text are converted with CAST.
--   * Missing values ('' in KT4, '-1' in Contents) become NULL.
--   * Each table is emptied before it is filled, so this file can be re-run safely.
--   * NULLIF runs before CAST: missing values are matched as text ('-1'), because
--     CAST('' AS INTEGER) would turn an empty string into 0 instead of NULL.

-- coupons: no missing values, only the type of duration changes (text -> integer ms)
DELETE FROM coupons;

INSERT INTO coupons (coupon_id, coupon_type, duration)
SELECT coupon_id,
       coupon_type,
       CAST(duration AS INTEGER)
FROM raw_coupons;

-- payments: rename type -> payment_type and duaration (CSV typo) -> duration; '-1' -> NULL
-- pass items have a duration but no question count; paygo items the opposite
DELETE FROM payments;

INSERT INTO payments (payment_item_id, payment_type, duration, number_of_questions)
SELECT payment_item_id,
       NULLIF(type, '-1'),
       CAST(NULLIF(duaration, '-1') AS INTEGER),
       CAST(NULLIF(number_of_questions, '-1') AS INTEGER)
FROM raw_payments;

-- questions: tags stays text ("1;2;179;181" is a list, not a number); '-1' -> NULL
DELETE FROM questions;

INSERT INTO questions (question_id, bundle_id, explanation_id, correct_answer, part, tags, deployed_at)
SELECT question_id,
       bundle_id,
       explanation_id,
       correct_answer,
       CAST(part AS INTEGER),
       NULLIF(tags, '-1'),
       CAST(NULLIF(deployed_at, '-1') AS INTEGER)
FROM raw_questions;

-- lectures: '-1' -> NULL in part, tags, video_length, deployed_at
DELETE FROM lectures;

INSERT INTO lectures (lecture_id, part, tags, video_length, deployed_at)
SELECT lecture_id,
       CAST(NULLIF(part,'-1')AS INTEGER),
       NULLIF(tags,'-1'),
       CAST(NULLIF(video_length,'-1')AS INTEGER),
       CAST(NULLIF(deployed_at,'-1')AS INTEGER)
FROM raw_lectures;


-- events: '' -> NULL; timestamp and cursor_time -> integer; item_type derived from item_id
-- Note: 38 video events (3 users) have item_id '-1' (video not recorded) and get item_type '-'.
-- They are kept on purpose: they are real activity and count toward retention.
-- DISTINCT drops 77,131 exact duplicate rows 
DELETE FROM events;

INSERT INTO events (user_id, timestamp, action_type, item_id, item_type,
                    cursor_time, source, user_answer, platform)
SELECT DISTINCT user_id,                       -- user_id
       cast(timestamp AS INTEGER),                       -- timestamp
       action_type,                       -- action_type
       item_id,                       -- item_id
       substr(item_id,1,1),                       -- item_type    (derived: first letter of item_id)
       CAST(NULLIF(cursor_time,'')AS INTEGER),                       -- cursor_time
       NULLIF(source,''),                       -- source
       NULLIF(user_answer,''),                       -- user_answer
       NULLIF(platform,'')                        -- platform     (last item: no comma)
FROM raw_events;



