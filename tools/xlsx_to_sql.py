#!/usr/bin/env python3
"""
xlsx_to_sql.py - turn the Google-Sheets spending tracker (exported as .xlsx) into SQL for Supabase.

Usage:  python xlsx_to_sql.py path/to/tracker.xlsx [output_dir]

Writes (output_dir defaults to ./sql):
  04_seed.sql           people, categories, tags, settings       (safe to commit: no emails, no spending)
  04a_emails.sql        person_emails                            (PRIVATE: real emails -> .gitignore)
  04b_import.sql        all transactions, one multi-row INSERT   (PRIVATE: real spending -> .gitignore)
  04c_parity_check.sql  expected totals per month+kind vs the DB (aggregates only)
  sync_log_additions.tsv  Sync Log rows for entries that had no clientId (paste into the Sync Log tab)

Rules:
  * clientId comes from the Sync Log. The Sync Log is never cleaned up when rows are deleted/reused,
    so for each (log,row) the LATEST mapping wins. Entries with no mapping get a new UUID.
  * Blank category type -> 'Spending'. Income categories get kind='Income', type='Income'.
  * The Audit tab is NOT imported.
"""
import sys, uuid, os
from collections import defaultdict
from datetime import datetime
from openpyxl import load_workbook

SRC = sys.argv[1] if len(sys.argv) > 1 else "tracker.xlsx"
OUT = sys.argv[2] if len(sys.argv) > 2 else "sql"
os.makedirs(OUT, exist_ok=True)

wb = load_workbook(SRC, data_only=True)

def q(s):                       # SQL string literal
    return "'" + str(s).replace("'", "''") + "'"

# ---------------------------------------------------------------- Setup tab
ws = wb["Setup"]
rows = list(ws.iter_rows(min_row=1, values_only=True))
hdr = next(i for i, r in enumerate(rows) if r[0] == "FOOD CATEGORIES")
body = rows[hdr + 1:]

cats = {"Food": [], "Household": [], "Other": [], "Income": []}   # kind -> [(name, type)]
for r in body:
    if r[0]: cats["Food"].append((r[0].strip(), "Spending"))
    if r[1]: cats["Household"].append((r[1].strip(), "Spending"))
    if r[2]: cats["Other"].append((r[2].strip(), (r[3] or "Spending").strip()))
    if r[7]: cats["Income"].append((r[7].strip(), "Income"))

people, emails = [], []
for r in body:
    if r[5] == "SETTINGS":          # people block ends where the SETTINGS block starts
        break
    if r[5]:
        people.append(r[5].strip())
        for e in (r[6] or "").split(","):
            if e.strip(): emails.append((r[5].strip(), e.strip().lower()))
tol = None
for i, r in enumerate(body):
    if r[5] and str(r[5]).startswith("Count a category"):
        tol = body[i + 1][5]
assert tol is not None, "even_tolerance not found"
print(f"Setup: {sum(len(v) for v in cats.values())} categories, {len(people)} people, {len(emails)} emails, tolerance={tol}")

# ---------------------------------------------------------------- Sync Log
sync = defaultdict(list)        # (log,row) -> [(logged_at, client_id, logged_by)]
for r in wb["Sync Log"].iter_rows(min_row=2, values_only=True):
    if r[0] and r[3] is not None:
        sync[(r[2], int(r[3]))].append((r[1], r[0], r[4]))
latest = {k: max(v, key=lambda x: x[0]) for k, v in sync.items()}

# ---------------------------------------------------------------- Log tabs
LOGS = [("Food Log", "Food", "Food"), ("Household Log", "Household", "Household"),
        ("Other Log", "Other", "Other shared"), ("Income Log", "Income", "Income")]
valid = {(k, n) for k, lst in cats.items() for n, _ in lst}
tx, additions, problems = [], [], []
for tab, kind, synckey in LOGS:
    for rno, r in enumerate(wb[tab].iter_rows(min_row=5, values_only=True), start=5):
        if r[0] is None and r[4] is None:
            continue
        date, who, cat, desc, amt = r[0], r[1], r[2], r[3], r[4]
        desc = (desc or "").strip()
        if not isinstance(date, datetime): problems.append(f"{tab} row {rno}: bad date {date!r}")
        if who not in people:               problems.append(f"{tab} row {rno}: unknown person {who!r}")
        if (kind, cat) not in valid:        problems.append(f"{tab} row {rno}: unknown category {cat!r}")
        if not isinstance(amt, (int, float)) or not (0 < amt <= 9999.99):
            problems.append(f"{tab} row {rno}: bad amount {amt!r}")
        if len(desc) > 80:                  problems.append(f"{tab} row {rno}: description > 80 chars")
        m = latest.get((synckey, rno))
        if m:
            cid, logged_by = m[1], m[2]
        else:
            cid, logged_by = str(uuid.uuid4()), None
            additions.append((cid, datetime.now().strftime("%Y-%m-%d %H:%M:%S"), synckey, rno, ""))
        tx.append(dict(cid=cid, date=date.date(), who=who, kind=kind, cat=cat, desc=desc,
                       amt=round(float(amt), 2), by=logged_by, ref=f"{kind}:row{rno}"))
if problems:
    print("PROBLEMS:"); [print("  ", p) for p in problems]; sys.exit(1)
assert len({t["cid"] for t in tx}) == len(tx), "duplicate clientId generated"
print(f"Transactions: {len(tx)}  (clientId from Sync Log: {len(tx)-len(additions)}, new: {len(additions)})")

# ---------------------------------------------------------------- 04_seed.sql
tags = ["groceries", "eating out", "recurring", "gift", "subscription", "savings", "transport", "health"]
L = ["-- 04_seed.sql  (multi-row INSERTs; run after 01-03, before 04a/04b)", "",
     "insert into people (name) values", ",\n".join(f"    ({q(p)})" for p in people) + ";", "",
     "insert into categories (kind, name, type, sort_order) values"]
rows_sql = []
for kind, lst in cats.items():
    for i, (n, t) in enumerate(lst, start=1):
        rows_sql.append(f"    ({q(kind)}, {q(n)}, {q(t)}, {i})")
L += [",\n".join(rows_sql) + ";", "",
      "insert into tags (name) values", ",\n".join(f"    ({q(t)})" for t in tags) + ";", "",
      "insert into app_settings (key, value) values", f"    ('even_tolerance', {q(tol)});", ""]
open(f"{OUT}/04_seed.sql", "w", encoding="utf-8").write("\n".join(L))

# ---------------------------------------------------------------- 04a_emails.sql  (private)
L = ["-- 04a_emails.sql  PRIVATE - contains real emails, keep out of GitHub", "",
     "insert into person_emails (person_id, email)",
     "select p.person_id, v.email",
     "from (values"]
L.append(",\n".join(f"    ({q(n)}, {q(e)})" for n, e in emails))
L += [") as v(name, email)", "join people p on p.name = v.name;", ""]
open(f"{OUT}/04a_emails.sql", "w", encoding="utf-8").write("\n".join(L))

# ---------------------------------------------------------------- 04b_import.sql  (private)
vals = ",\n".join(
    f"    ({q(t['cid'])}, {q(t['date'])}, {q(t['who'])}, {q(t['kind'])}, {q(t['cat'])}, "
    f"{q(t['desc'])}, {t['amt']:.2f}, {q(t['by']) if t['by'] else 'null'}, {q(t['ref'])})" for t in tx)
L = ["-- 04b_import.sql  PRIVATE - real spending data, keep out of GitHub",
     "-- One multi-row INSERT. Names are resolved to ids by joins; if a name did not match, the row would",
     "-- silently vanish, so the DO block at the end aborts the whole script unless exactly "
     f"{len(tx)} rows landed.", "",
     "insert into transactions (client_id, entry_date, paid_by, category_id, description, amount, logged_by, origin, sheet_ref)",
     "select v.client_id::uuid, v.entry_date::date, p.person_id, c.category_id, v.descr, v.amount::numeric(6,2),",
     "       lb.person_id, 'import', v.ref",
     "from (values", vals, ") as v(client_id, entry_date, who, kind, cat, descr, amount, logged_by, ref)",
     "join people     p  on p.name = v.who",
     "join categories c  on c.kind = v.kind and c.name = v.cat",
     "left join people lb on lb.name = v.logged_by;", "",
     "do $$",
     "declare n int;",
     "begin",
     "    select count(*) into n from transactions where origin = 'import';",
     f"    if n <> {len(tx)} then",
     f"        raise exception 'Import check failed: expected {len(tx)} rows, found %', n;",
     "    end if;",
     "end $$;", ""]
open(f"{OUT}/04b_import.sql", "w", encoding="utf-8").write("\n".join(L))

# ---------------------------------------------------------------- 04c_parity_check.sql
agg = defaultdict(lambda: [0, 0.0])
for t in tx:
    k = (t["date"].replace(day=1), t["kind"]); agg[k][0] += 1; agg[k][1] += t["amt"]
exp = ",\n".join(f"    ({q(m)}, {q(k)}, {n}, {s:.2f})" for (m, k), (n, s) in sorted(agg.items()))
L = ["-- 04c_parity_check.sql  expected totals from the xlsx vs what is in the database",
     "-- Result: ZERO rows = parity OK. Any row returned is a difference.", "",
     "with expected(month, kind, entries, total) as (values", exp, "),",
     "actual as (",
     "    select date_trunc('month', t.entry_date)::date as month, c.kind, count(*) as entries, sum(t.amount) as total",
     "    from transactions t join categories c on c.category_id = t.category_id",
     "    group by 1, 2",
     ")",
     "select coalesce(e.month::date, a.month) as month, coalesce(e.kind, a.kind) as kind,",
     "       e.entries as xlsx_entries, a.entries as db_entries, e.total as xlsx_total, a.total as db_total",
     "from expected e",
     "full outer join actual a on a.month = e.month::date and a.kind = e.kind",
     "where e.entries is distinct from a.entries or e.total is distinct from a.total",
     "order by 1, 2;", ""]
open(f"{OUT}/04c_parity_check.sql", "w", encoding="utf-8").write("\n".join(L))

# ---------------------------------------------------------------- sync_log_additions.tsv
with open(f"{OUT}/sync_log_additions.tsv", "w", encoding="utf-8") as f:
    f.write("Client ID\tLogged At\tLog\tRow\tLogged By\n")
    for a in additions: f.write("\t".join(map(str, a)) + "\n")

print("Written to", OUT)
for (m, k), (n, s) in sorted(agg.items()): print(f"  {m:%Y-%m} {k:<10} {n:>3} entries  {s:>9.2f}")
