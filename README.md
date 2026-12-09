# Shared Spending Tracker: PostgreSQL / Supabase database

Database layer of a two-person spending tracker. A Flutter app and a Google Sheet currently hold the data;
this project adds a PostgreSQL (Supabase) backend with a normalised schema, integrity constraints, views,
a function, a procedure, triggers, indexes and Row Level Security. It was built as a university database
project and is designed to later run next to the existing app (dual-write, reads switched after a parity check).

## Schema

```mermaid
erDiagram
    people ||--o{ person_emails : "has several"
    people ||--o{ transactions : "paid_by"
    people |o--o{ transactions : "logged_by (optional)"
    categories ||--o{ transactions : "classifies"
    transactions ||--o{ transaction_tags : "has"
    tags ||--o{ transaction_tags : "labels"
    people |o--o{ audit_log : "changed_by"
    transactions ||..o{ audit_log : "logical link, no FK"

    people {
        int person_id PK
        varchar name UK
        uuid auth_user_id UK
        timestamptz created_at
    }
    person_emails {
        int email_id PK
        int person_id FK
        varchar email UK
    }
    categories {
        int category_id PK
        varchar kind
        varchar name
        varchar type
        boolean is_active
        smallint sort_order
    }
    transactions {
        bigint transaction_id PK
        uuid client_id UK
        date entry_date
        int paid_by FK
        int category_id FK
        varchar description
        numeric amount
        int logged_by FK
        varchar origin
        varchar sheet_ref UK
        timestamptz created_at
        timestamptz updated_at
    }
    tags {
        int tag_id PK
        varchar name UK
    }
    transaction_tags {
        bigint transaction_id PK
        int tag_id PK
    }
    audit_log {
        bigint audit_id PK
        bigint transaction_id
        varchar action
        int changed_by FK
        timestamptz changed_at
        jsonb old_row
        jsonb new_row
    }
    app_settings {
        int setting_id PK
        varchar key UK
        varchar value
    }
```

Design points:
- Every table has an auto-increment (identity) primary key; `transaction_tags` uses a composite key.
- **1NF**: a person can have several emails, so emails live in their own table instead of a list column.
- **Many-to-many**: `transactions` to `tags` through the junction table `transaction_tags`.
- **Integrity**: foreign keys, `UNIQUE` constraints (`client_id`, `sheet_ref`, `(kind, name)`), `CHECK` constraints
  (`0 < amount <= 9999.99`, allowed `kind`, `type`, `origin`, lowercase emails).
- **`client_id` is unique**, so a retried write is harmless (`sp_add_transaction` uses `ON CONFLICT DO NOTHING`).
- `audit_log` has no foreign key on purpose, so the history survives deletes of the audited row.

## Database objects

| Object | Name | Purpose |
|---|---|---|
| View (3 tables) | `v_transaction_details` | transactions joined with people and categories |
| View (grouped) | `v_monthly_totals` | totals per month, kind, category and person |
| Function | `fn_month_total(year, month, person_id)` | spending in a month |
| Procedure | `sp_add_transaction(...)` | idempotent insert by `client_id` |
| Trigger | `trg_transactions_touch` | keeps `updated_at` current |
| Trigger | `trg_transactions_audit` | writes old and new row as JSON on update and delete |
| Indexes | `ix_transactions_*`, `ix_transaction_tags_tag`, `ix_audit_log_transaction` | see `sql/02_indexes.sql` |
| Security | Row Level Security on all tables | enabled; policies come with Supabase Auth |

## Files and run order

| File | What it does |
|---|---|
| `sql/01_schema.sql` | tables, constraints, RLS enabled |
| `sql/02_indexes.sql` | non-unique indexes |
| `sql/03_programmability.sql` | views, function, procedure, triggers |
| `sql/04_seed.sql` | people, categories, tags, settings |
| `sql/04c_parity_check.sql` | compares expected monthly totals with the database (zero rows = match) |
| `sql/04d_tags.sql` | many-to-many demo data |
| `sql/05_dml_triggers.sql` | insert, update, delete and trigger demo on a throwaway row |
| `sql/06_queries.sql` | Q1-Q12: joins, grouping, aggregates, subquery, window functions, CTE, anti-join |
| `sql/07_performance.sql` | 100k-row index demo with `EXPLAIN ANALYZE`; DELETE vs TRUNCATE |
| `sql/08_bulk_dml_transactions.sql` | bulk DML, `COMMIT`/`ROLLBACK`, pagination and `RIGHT JOIN` demos |
| `tools/xlsx_to_sql.py` | generates the seed and import SQL from the spreadsheet export |

Run `01` to `04`, then the private import files generated locally by `tools/xlsx_to_sql.py`
(`04a_emails.sql`, `04b_import.sql`; not in this repo because they contain personal data), then `04c`, `04d`, and the demos `05` to `07`.
Run the blocks in `08_bulk_dml_transactions.sql` one at a time after the other demos; run its cleanup block last.

## Performance demo (100,000 rows, scratch table)

| Query | Without index | With index |
|---|---|---|
| A: one person, one month (about 2% of rows) | 9.7 ms | 6.8 ms |
| B: one month, totals per category | 12.2 ms | 5.2 ms |
| C: `paid_by = 1` (about 50% of rows) | 34.8 ms | planner keeps a sequential scan, correctly |

TODO: add the plan type (Seq Scan / Index Scan) for A and B, and re-run with 1,000,000 rows for a clearer gap.

## Security notes

- No keys, passwords or personal data are committed. Real emails and spending are imported from local files that are git-ignored.
- RLS is enabled on every table with no public policies. The service-role key is never placed in an app or a sheet that others can edit.

## Roadmap

Supabase Auth and RLS policies, Apps Script changes (`clientId`, `reconcile()`), a dual-write Flutter layer with an outbox,
a parity check between both read paths, and a reporting sheet fed from the views.