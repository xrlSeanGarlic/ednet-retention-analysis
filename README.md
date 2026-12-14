# EdNet Product Analytics: Which First-Day Behaviors Go With New-User Retention?

SQL + BI portfolio project analyzing user-level interaction logs from Santa, a mobile/web AI tutoring app for TOEIC preparation.

## Business question
New users start with a diagnosis (placement) test. What share of them come back, and which first-day behaviors are associated with coming back?

## Key findings (sample of 30,000 users; 27,935 new users)
| Metric | Window after first event | Users counted | Retention |
|---|---|---|---|
| D1 | day 1 (24-48h) | 27,935 | 7.3% |
| Early return | days 1-6 | 27,834 | 13.3% |
| W1 | days 7-13 | 27,292 | 7.2% |

1. **D1 alone understates early return.** 45% of users who came back within the first week (1,673 of 3,703) skipped day 1. Early return is reported next to D1 for this reason.
2. **Users who moved from the diagnosis into regular study on day 0 were far more likely to return.** 26% of new users (7,389) used another study feature (such as `sprint`) within 24 hours of their first event.

   | Day-0 behavior | D1 | W1 |
   |---|---|---|
   | Started study on day 0 (7,389) | 22.0% (±0.9) | 19.5% (±0.9) |
   | Diagnosis only (20,546) | 2.0% (±0.2) | 2.7% (±0.2) |

   ± = 95% confidence interval. The gap holds on W1 (days 7-13), so it is not just one long session running past the 24-hour mark. Only 6% of the D1 returns in the "started study" group were sessions that continued across that mark, and removing them still leaves 20.6% vs 2.0%.
3. **This is an association, not a cause.** Users who keep studying after the test are likely more motivated to begin with (self-selection). The data cannot separate the effect of starting a study session from the motivation behind it.

## Recommendation
Test a prompt at the end of the diagnosis that takes the user straight into a first short study session (A/B test, randomized by user; primary metric W1, also track D1 and early return).

Illustrative impact (assumptions, not a forecast): if the prompt moved 10% of diagnosis-only users into a study session on day 0, and those users gained half of the observed W1 gap, overall W1 would rise from 7.2% to about 7.8% (about 170 more returning users per 27,000 new users). Both numbers are assumptions; the A/B test is what would measure the real effect.

## Method
- **New users:** first event comes from `diagnosis` (see "New users" below).
- **Days** are counted in 24-hour blocks from each user's first event (timestamps are shifted, so calendar days are not used). Day 0 = first 24 hours.
- **Right censoring:** a user counts for a metric only if the data covers that metric's whole window (for example, W1 needs 14 days of data after the first event). So each metric has its own denominator.
- SQL: `sql/04_retention.sql` (new users with `ROW_NUMBER`, active days, retention flags, day-0 behavior, retention by segment, a day 1-30 retention curve, and a one-row-per-user view for dashboard measures).

## How to reproduce
1. Download EdNet KT4 and Contents (see Data). Sample and load: `scripts/sample_kt4.py`, `scripts/load_raw.py`.
2. Run `sql/01_schema.sql`, `sql/02_transform.sql`, `sql/03_quality_checks.sql`, `sql/04_retention.sql` with `python scripts/run_sql.py --db data/ednet.db <file>`.
3. Export the dashboard tables: `python scripts/export_csv.py --db data/ednet.db --out data/exports`.

## Deliverables
- `sql/`: schema, cleaning, quality checks and retention analysis (CTEs, joins, window functions)
- Tableau Public dashboard: [EdNet New-User Retention](https://public.tableau.com/app/profile/sean.lin5185/viz/EdNetNew-UserRetention/New-userretentionandday-0behaviorEdNetsample)
- Power BI report: `dashboards/powerbi_retention.png` (one page: KPI cards from DAX measures, retention by day-0 behavior, day 1-30 curve, platform slicer)

## Data
EdNet (KT4 + Contents), released by Riiid under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) for non-commercial research use. Raw data is not redistributed in this repository; download it from the [official EdNet repository](https://github.com/riiid/ednet).

Note: EdNet timestamps are shifted by fixed values for privacy, so this project only uses relative time (days since first activity, gaps between actions), not calendar dates.

### New users (analysis population)
A user counts as a new user when their first event (ordered by timestamp, then load order) comes from `diagnosis`, the onboarding placement test: 27,935 of the 30,000 sampled users (93.1%). The other 6.9% are excluded: 4.9% start with a payment, refund or coupon, and 2.0% start from another study entry point (such as `sprint` or `my_note`). Both groups look like returning users who started before data collection: in the full data, users whose first non-empty source is not `diagnosis` pay at 9x the rate (53.8% vs 6.0%). This rule is conservative: a genuinely new user who pays before doing anything is also excluded. Of the 1,467 users who start with a payment, refund or coupon, 880 later take the diagnosis test (848 within 24 hours of their first event), so some of them may be new users who paid right away; others may be switching accounts or coming from another product. They are kept out (about 3% of potential new users). Results apply to this population only.

### Data notes (found while loading)
- Sample: 30,000 users drawn at random (seed 42) from 297,915 KT4 users, 13,537,310 events. Pay rate, first platform, first source and activity span all match the full population within 0.4 percentage points.
- Missing values are encoded as `-1` in Contents and as empty strings in KT4. Both are converted to `NULL` in `sql/02_transform.sql`.
- 77,131 exact duplicate events (0.57% of rows, 1,351 users) were removed with `SELECT DISTINCT` in `sql/02_transform.sql`. 84% of them are repeated `play_audio` / `pause_audio` rows written in the same millisecond (one user had 94 identical copies of the same event), and 9,529 are repeated `respond` rows. `pay`, `enter` and `submit` had no duplicates. Final table: 13,460,179 events.
- Events in the same millisecond are not always duplicates: after deduplication, up to 3 different events still share a timestamp (for example `submit` followed by `enter`), so `(user_id, timestamp)` is not a key.
- `questions.deployed_at` is not a reliable release date: 55% of answers are recorded before it, and over 1,000 questions share the same deployment day. It is not used for timing.
- Time shift check: events by hour of day show a strong daily cycle (busiest hour has 9.4x the events of the quietest), which per-user random shifts would have flattened. So all users appear to be shifted together, relative times can be compared across users, and the global last timestamp is used as the end of the observation window for right censoring.
- 38 events (3 users, `play_video` / `pause_video` on web) have `item_id = -1`: the video watched was not recorded. They are kept because they are real activity (they count toward retention), and they get `item_type = '-'`.

Citation:
> Choi, Y., Lee, Y., Shin, D., Cho, J., Park, S., Lee, S., Baek, J., Bae, C., Kim, B., & Heo, J. (2020). EdNet: A Large-Scale Hierarchical Dataset in Education. *Artificial Intelligence in Education (AIED 2020)*, LNCS 12164, 69–73. https://doi.org/10.1007/978-3-030-52240-7_13
