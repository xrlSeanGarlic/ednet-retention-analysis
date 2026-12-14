"""Export the dashboard tables from the SQLite database to CSV files.

Run sql/04_retention.sql first; it builds the tables and the view exported here.

Usage:
    python scripts/export_csv.py --db data/ednet.db --out data/exports
"""

import argparse
import csv
import sqlite3
from pathlib import Path

# table or view name -> ORDER BY clause (keeps the files stable between runs)
EXPORTS = {
    "retention_summary": "segment, metric_order",
    "daily_active": "segment, day_n",
    "user_retention": "user_id",
}


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--db", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(args.db)
    try:
        for name, order_by in EXPORTS.items():
            cur = con.execute(f"SELECT * FROM {name} ORDER BY {order_by}")
            headers = [d[0] for d in cur.description]
            rows = cur.fetchall()
            path = args.out / f"{name}.csv"
            with path.open("w", newline="", encoding="utf-8") as f:
                writer = csv.writer(f)
                writer.writerow(headers)
                writer.writerows(rows)
            print(f"{name}: {len(rows)} rows -> {path}")
    finally:
        con.close()


if __name__ == "__main__":
    main()
