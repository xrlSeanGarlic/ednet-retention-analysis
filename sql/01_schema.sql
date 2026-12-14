-- 01_schema.sql
-- Final (typed) tables for the EdNet analysis database (SQLite).
--
-- events    : fact table, one row per logged user action (from EdNet-KT4, sampled users)
-- questions, lectures, payments, coupons : dimension tables (from EdNet-Contents)
--
-- Conventions
--   * Timestamps and durations are INTEGER milliseconds.
--   * Missing values (empty strings in KT4, -1 in Contents) are stored as NULL.
--   * NOT NULL only on columns that are never missing in the data AND must
--     exist for the row to make sense.

CREATE TABLE events (
    event_id     INTEGER PRIMARY KEY,   -- auto-numbered surrogate key; (user_id, timestamp) is NOT unique
    user_id      TEXT    NOT NULL,      -- e.g. u10079
    timestamp    INTEGER NOT NULL,      -- ms, shifted by EdNet for privacy
    action_type  TEXT    NOT NULL,      -- enter / respond / submit / pay / ...
    item_id      TEXT    NOT NULL,      -- e.g. q4038, b63, e5539, l257, p96, c76
    item_type    TEXT    NOT NULL,      -- first letter of item_id: q/b/e/l/p/c
    cursor_time  INTEGER,               -- ms; only for audio/video actions
    source       TEXT,                  -- NULL for pay / refund / enroll_coupon
    user_answer  TEXT,                  -- only for respond / erase_choice
    platform     TEXT                   -- mobile / web; NULL for pay / refund / enroll_coupon
);

-- Most queries work per user in time order.
CREATE INDEX idx_events_userts ON events (user_id, timestamp);

CREATE TABLE questions (
    question_id     TEXT PRIMARY KEY,   -- e.g. q1
    bundle_id       TEXT,               -- e.g. b1
    explanation_id  TEXT,               -- e.g. e1
    correct_answer  TEXT NOT NULL,      -- a question must have an answer; needed for accuracy
    part            INTEGER,            -- TOEIC part 1-7
    tags            TEXT,               -- e.g. 1;2;179;181 (semicolon-separated)
    deployed_at     INTEGER             -- ms when the question went live (not when a user answered it)
);

CREATE TABLE lectures (
    lecture_id    TEXT PRIMARY KEY,     -- e.g. l1259
    part          INTEGER,              -- e.g. 1
    tags          TEXT,                 -- e.g. 142 (can be several, separated by ;)
    video_length  INTEGER,              -- ms
    deployed_at   INTEGER               -- ms
);

CREATE TABLE payments (
    payment_item_id      TEXT PRIMARY KEY,   -- e.g. p1
    payment_type         TEXT,               -- CSV column "type": pass / paygo
    duration             INTEGER,            -- CSV column "duaration" (typo); ms
    number_of_questions  INTEGER             -- paygo only
);

CREATE TABLE coupons (
    coupon_id    TEXT PRIMARY KEY,      -- e.g. c1
    coupon_type  TEXT    NOT NULL,      -- e.g. type-0; meaning not documented
    duration     INTEGER NOT NULL       -- ms
);
