"""Scan every user file in EdNet-KT4.zip and write one summary row per user.

The zip holds ~298k small CSVs (one per user). We read them straight from
the archive instead of extracting 6 GB of files to disk.

Purpose: get full-population numbers (how many users ever pay, how long each
user is observed, data-quality flags) BEFORE deciding how to sample users for
the SQLite database. No events are written out here, only per-user summaries.

Usage:
    python scripts/scan_kt4.py --zip data/raw/EdNet-KT4.zip \
        --out data/interim/kt4_user_summary.csv [--limit 2000]
"""

import argparse
import csv
import io
import time
import zipfile
from pathlib import Path

MS_PER_DAY = 86_400_000

OUT_FIELDS = [
    "user_id",
    "n_events",
    "first_ts",
    "last_ts",
    "span_days",          # (last_ts - first_ts) in days, float
    "n_active_days",      # distinct day offsets since first_ts (relative days, not calendar days)
    "n_respond",
    "n_pay",
    "first_pay_ts",
    "n_refund",
    "n_enroll_coupon",
    "first_platform",     # platform of the earliest event that has one
    "first_source",       # source of the earliest event that has one
    "first_action",       # action_type of the earliest event
    "n_mobile",
    "n_web",
    "n_out_of_order",     # rows whose timestamp is earlier than the previous row
    "n_bad_rows",         # rows with a missing or non-numeric timestamp
]


def summarize_user(user_id, lines):
    """Build one summary dict from an iterable of CSV rows (dicts) for one user."""
    s = {f: 0 for f in OUT_FIELDS}
    s["user_id"] = user_id
    s["first_ts"] = s["last_ts"] = s["first_pay_ts"] = None
    s["first_platform"] = s["first_source"] = s["first_action"] = ""

    # Earliest timestamp seen so far for "first_*" fields. We do not assume the
    # file is sorted; instead we count out-of-order rows as a quality check.
    first_platform_ts = first_source_ts = None
    prev_ts = None
    day_offsets = []

    for row in lines:
        try:
            ts = int(row["timestamp"])
        except (TypeError, ValueError):
            s["n_bad_rows"] += 1
            continue

        s["n_events"] += 1
        if prev_ts is not None and ts < prev_ts:
            s["n_out_of_order"] += 1
        prev_ts = ts

        action = row["action_type"]
        platform = row["platform"]
        source = row["source"]

        if s["first_ts"] is None or ts < s["first_ts"]:
            s["first_ts"] = ts
            s["first_action"] = action
        if s["last_ts"] is None or ts > s["last_ts"]:
            s["last_ts"] = ts
        day_offsets.append(ts)

        if platform and (first_platform_ts is None or ts < first_platform_ts):
            first_platform_ts, s["first_platform"] = ts, platform
        if source and (first_source_ts is None or ts < first_source_ts):
            first_source_ts, s["first_source"] = ts, source

        if platform == "mobile":
            s["n_mobile"] += 1
        elif platform == "web":
            s["n_web"] += 1

        if action == "respond":
            s["n_respond"] += 1
        elif action == "pay":
            s["n_pay"] += 1
            if s["first_pay_ts"] is None or ts < s["first_pay_ts"]:
                s["first_pay_ts"] = ts
        elif action == "refund":
            s["n_refund"] += 1
        elif action == "enroll_coupon":
            s["n_enroll_coupon"] += 1

    if s["n_events"]:
        # Day offsets need the final first_ts, so compute them after the loop.
        s["n_active_days"] = len({(t - s["first_ts"]) // MS_PER_DAY for t in day_offsets})
        s["span_days"] = round((s["last_ts"] - s["first_ts"]) / MS_PER_DAY, 3)
    else:
        s["span_days"] = ""
    for k in ("first_ts", "last_ts", "first_pay_ts"):
        if s[k] is None:
            s[k] = ""
    return s


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--zip", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--limit", type=int, default=None, help="only scan the first N user files (for testing)")
    args = ap.parse_args()

    args.out.parent.mkdir(parents=True, exist_ok=True)
    start = time.time()

    with zipfile.ZipFile(args.zip) as zf, open(args.out, "w", newline="", encoding="utf-8") as fout:
        names = sorted(n for n in zf.namelist() if n.endswith(".csv"))
        if args.limit:
            names = names[: args.limit]
        writer = csv.DictWriter(fout, fieldnames=OUT_FIELDS)
        writer.writeheader()

        n_users = n_payers = 0
        for i, name in enumerate(names, 1):
            user_id = Path(name).stem  # "KT4/u123.csv" -> "u123"
            with zf.open(name) as raw:
                reader = csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8", newline=""))
                s = summarize_user(user_id, reader)
            writer.writerow(s)
            n_users += 1
            n_payers += s["n_pay"] > 0
            if i % 20_000 == 0:
                print(f"{i:,}/{len(names):,} files, {time.time() - start:,.0f}s", flush=True)

    print(f"done: {n_users:,} users, {n_payers:,} ever paid "
          f"({n_payers / max(n_users, 1):.2%}), {time.time() - start:,.0f}s -> {args.out}")


if __name__ == "__main__":
    main()
