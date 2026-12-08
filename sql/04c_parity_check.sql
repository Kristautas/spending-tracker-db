-- 04c_parity_check.sql  expected totals from the xlsx vs what is in the database
-- Result: ZERO rows = parity OK. Any row returned is a difference.

with expected(month, kind, entries, total) as (values
    ('2026-09-01', 'Income', 4, 2016.64),
    ('2026-10-01', 'Food', 44, 356.69),
    ('2026-10-01', 'Household', 14, 837.71),
    ('2026-10-01', 'Income', 5, 2299.00),
    ('2026-10-01', 'Other', 25, 619.86),
    ('2026-11-01', 'Food', 27, 321.12),
    ('2026-11-01', 'Household', 11, 864.24),
    ('2026-11-01', 'Other', 28, 915.94),
    ('2026-12-01', 'Food', 9, 137.13),
    ('2026-12-01', 'Household', 5, 48.75),
    ('2026-12-01', 'Other', 9, 492.02)
),
actual as (
    select date_trunc('month', t.entry_date)::date as month, c.kind, count(*) as entries, sum(t.amount) as total
    from transactions t join categories c on c.category_id = t.category_id
    group by 1, 2
)
select coalesce(e.month::date, a.month) as month, coalesce(e.kind, a.kind) as kind,
       e.entries as xlsx_entries, a.entries as db_entries, e.total as xlsx_total, a.total as db_total
from expected e
full outer join actual a on a.month = e.month::date and a.kind = e.kind
where e.entries is distinct from a.entries or e.total is distinct from a.total
order by 1, 2;