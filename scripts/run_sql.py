"""Run a .sql file (or an inline query) against the SQLite database and print results.

Statements are run one at a time, in order. For any statement that returns
rows (e.g. SELECT), the first --max-rows rows are printed as a table.
Execution stops at the first error and reports which statement failed.

Usage:
    python scripts/run_sql.py --db data/ednet.db sql/02_transform.sql
    python scripts/run_sql.py --db data/ednet.db -q "SELECT COUNT(*) FROM events"
"""

import argparse
import sqlite3
import sys
import time
from pathlib import Path


def split_statements(sql):
    """Split a script into complete statements using SQLite's own parser."""
    # Cut at every ';' and glue pieces back together until SQLite agrees the
    # statement is complete (so ';' inside strings or comments is handled).
    stmts, buf = [], ""
    for piece in sql.split(";"):
        buf += piece + ";"
        if sqlite3.complete_statement(buf):
            stmts.append(buf)
            buf = ""
    stmts.append(buf[:-1])  # trailing text after the last ';' (or a statement without one)

    def has_code(s):
        body = s.strip().rstrip(";")  # a lone ';' (e.g. after the last statement) is not code
        return any(l.strip() and not l.strip().startswith("--") for l in body.splitlines())

    return [s.strip() for s in stmts if has_code(s)]


def print_table(cursor, rows, total_note):
    headers = [d[0] for d in cursor.description]
    cells = [[("NULL" if v is None else str(v)) for v in r] for r in rows]
    widths = [max(len(h), *(len(r[i]) for r in cells)) if cells else len(h) for i, h in enumerate(headers)]
    line = " | ".join(h.ljust(w) for h, w in zip(headers, widths))
    print(line)
    print("-+-".join("-" * w for w in widths))
    for r in cells:
        print(" | ".join(v.ljust(w) for v, w in zip(r, widths)))
    print(total_note)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--db", required=True, type=Path)
    ap.add_argument("file", nargs="?", type=Path, help=".sql file to run")
    ap.add_argument("-q", "--query", help="inline SQL instead of a file")
    ap.add_argument("--max-rows", type=int, default=30)
    args = ap.parse_args()

    if not args.db.exists():
        sys.exit(f"database not found: {args.db}")
    sql = args.query if args.query else args.file.read_text(encoding="utf-8")

    con = sqlite3.connect(args.db)
    for i, stmt in enumerate(split_statements(sql), 1):
        first_line = next(l for l in stmt.splitlines() if l.strip() and not l.strip().startswith("--"))
        start = time.time()
        try:
            cur = con.execute(stmt)
        except sqlite3.Error as e:
            con.rollback()
            sys.exit(f"\n[statement {i}] ERROR: {e}\n  -> {first_line.strip()[:100]}")
        if cur.description:  # statement returned rows
            rows = cur.fetchmany(args.max_rows + 1)
            more = len(rows) > args.max_rows
            print(f"\n[statement {i}] {first_line.strip()[:80]}")
            print_table(cur, rows[: args.max_rows],
                        f"({args.max_rows}+ rows, showing first {args.max_rows})" if more else f"({len(rows)} rows)")
        else:
            print(f"[statement {i}] ok, {cur.rowcount if cur.rowcount >= 0 else '-'} rows affected, "
                  f"{time.time() - start:.1f}s  -> {first_line.strip()[:70]}")
        con.commit()
    con.close()


if __name__ == "__main__":
    main()
