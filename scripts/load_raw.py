"""Load the sampled EdNet CSVs into SQLite staging tables, unchanged.

Every raw_* table has the CSV's own column names and stores every value as
TEXT, exactly as it appears in the file (empty fields stay '', -1 stays '-1').
No cleaning happens here on purpose: type conversion, NULL handling and
derived columns are done in SQL (sql/02_transform.sql), where the rules are
visible and reviewable.

Re-running the script drops and rebuilds the raw_* tables only; the final
tables from sql/01_schema.sql are not touched.

Usage:
    python scripts/load_raw.py --db data/ednet.db \
        --events data/interim/kt4_sample_events.csv \
        --contents data/raw/contents
"""

import argparse
import csv
import sqlite3
import time
from pathlib import Path

BATCH = 100_000

# raw table name -> CSV file name (events path is passed separately)
CONTENT_FILES = {
    "raw_questions": "questions.csv",
    "raw_lectures": "lectures.csv",
    "raw_payments": "payments.csv",
    "raw_coupons": "coupons.csv",
}


def load_csv(con, table, path):
    """Create `table` with all-TEXT columns named after the CSV header, then load every row."""
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader)
        cols = ", ".join(f'"{c}" TEXT' for c in header)
        con.execute(f'DROP TABLE IF EXISTS "{table}"')
        con.execute(f'CREATE TABLE "{table}" ({cols})')

        placeholders = ", ".join("?" for _ in header)
        sql = f'INSERT INTO "{table}" VALUES ({placeholders})'
        n_rows, batch = 0, []
        for row in reader:
            if len(row) != len(header):
                raise ValueError(f"{path}: row {n_rows + 2} has {len(row)} fields, expected {len(header)}")
            batch.append(row)
            if len(batch) == BATCH:
                con.executemany(sql, batch)
                n_rows += len(batch)
                batch = []
        if batch:
            con.executemany(sql, batch)
            n_rows += len(batch)
    con.commit()

    in_db = con.execute(f'SELECT COUNT(*) FROM "{table}"').fetchone()[0]
    if in_db != n_rows:
        raise SystemExit(f"{table}: read {n_rows:,} rows from CSV but table has {in_db:,}")
    return header, n_rows


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--db", required=True, type=Path)
    ap.add_argument("--events", required=True, type=Path)
    ap.add_argument("--contents", required=True, type=Path)
    args = ap.parse_args()

    args.db.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(args.db)
    # Faster bulk load. Safe here because the raw tables can always be rebuilt from the CSVs.
    con.execute("PRAGMA journal_mode = OFF")
    con.execute("PRAGMA synchronous = OFF")

    jobs = [("raw_events", args.events)] + [(t, args.contents / f) for t, f in CONTENT_FILES.items()]
    for table, path in jobs:
        start = time.time()
        header, n = load_csv(con, table, path)
        print(f"{table:<14} {n:>12,} rows  {time.time() - start:6.1f}s  columns: {', '.join(header)}")
    con.close()


if __name__ == "__main__":
    main()
