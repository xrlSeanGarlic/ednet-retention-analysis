"""Draw a simple random sample of users from EdNet-KT4 and extract their events.

Inputs:
  - data/interim/kt4_user_summary.csv  (from scan_kt4.py, one row per user)
  - data/raw/EdNet-KT4.zip

Outputs:
  - <out_dir>/sample_user_ids.txt   one user_id per line (the sampling frame record)
  - <out_dir>/kt4_sample_events.csv all events of sampled users, with a user_id column added
  - a printed sample-vs-population check

Sampling rule: simple random sample of --n users from ALL users, fixed --seed.
No filtering here on purpose: the "new user" definition is applied later in SQL,
so the rule stays visible and reviewable in the cleaning queries.

Usage:
    python scripts/sample_kt4.py --summary data/interim/kt4_user_summary.csv \
        --zip data/raw/EdNet-KT4.zip --out-dir data/interim --n 30000 --seed 42
"""

import argparse
import csv
import io
import random
import time
import zipfile
from pathlib import Path

EVENT_FIELDS = ["timestamp", "action_type", "item_id", "cursor_time", "source", "user_answer", "platform"]


def load_summary(path):
    with open(path, newline="", encoding="utf-8") as f:
        return {r["user_id"]: r for r in csv.DictReader(f)}


def describe(rows, label):
    """Print a few population-level stats so sample and population can be compared."""
    n = len(rows)
    payers = sum(int(r["n_pay"]) > 0 for r in rows)
    mobile = sum(r["first_platform"] == "mobile" for r in rows)
    diag = sum(r["first_source"] == "diagnosis" for r in rows)
    spans = sorted(float(r["span_days"]) for r in rows)
    ge1 = sum(s >= 1 for s in spans)
    ge7 = sum(s >= 7 for s in spans)
    events = sum(int(r["n_events"]) for r in rows)
    print(f"{label:<11} users={n:>7,}  events={events:>12,}  pay_rate={payers / n:6.2%}  "
          f"first_mobile={mobile / n:6.2%}  first_diagnosis={diag / n:6.2%}  "
          f"span>=1d={ge1 / n:6.2%}  span>=7d={ge7 / n:6.2%}")


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--summary", required=True, type=Path)
    ap.add_argument("--zip", required=True, type=Path)
    ap.add_argument("--out-dir", required=True, type=Path)
    ap.add_argument("--n", type=int, default=30_000)
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    summary = load_summary(args.summary)
    # Sort before sampling so the result depends only on the seed,
    # not on the order rows happen to appear in the summary file.
    all_ids = sorted(summary)
    sample_ids = sorted(random.Random(args.seed).sample(all_ids, args.n))

    args.out_dir.mkdir(parents=True, exist_ok=True)
    (args.out_dir / "sample_user_ids.txt").write_text("\n".join(sample_ids) + "\n", encoding="utf-8")

    describe(list(summary.values()), "population")
    describe([summary[u] for u in sample_ids], "sample")

    start = time.time()
    n_rows = 0
    out_path = args.out_dir / "kt4_sample_events.csv"
    with zipfile.ZipFile(args.zip) as zf, open(out_path, "w", newline="", encoding="utf-8") as fout:
        writer = csv.writer(fout)
        writer.writerow(["user_id"] + EVENT_FIELDS)
        for i, user_id in enumerate(sample_ids, 1):
            with zf.open(f"KT4/{user_id}.csv") as raw:
                reader = csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8", newline=""))
                if reader.fieldnames != EVENT_FIELDS:
                    raise ValueError(f"{user_id}: unexpected columns {reader.fieldnames}")
                for row in reader:
                    writer.writerow([user_id] + [row[f] for f in EVENT_FIELDS])
                    n_rows += 1
            if i % 5_000 == 0:
                print(f"{i:,}/{len(sample_ids):,} users, {n_rows:,} rows, {time.time() - start:,.0f}s", flush=True)

    expected = sum(int(summary[u]["n_events"]) for u in sample_ids)
    print(f"done: wrote {n_rows:,} event rows (expected {expected:,}) -> {out_path}")
    if n_rows != expected:
        raise SystemExit("row count mismatch between extract and summary")


if __name__ == "__main__":
    main()
