-- 07_performance.sql  performance demo on a SCRATCH table (perf_tx). Real tables are never touched.
-- Run ONE block at a time (select it, press Run). Write down "Execution Time" from each EXPLAIN for the report.
-- Supabase auto-enables RLS on new tables; you run as the owner, so that does not get in the way.

-- BLOCK 1: create the scratch table and load 100,000 random rows (about 700 days, 2 people, 27 categories)
drop table if exists perf_tx;
create table perf_tx (
    id          bigint generated always as identity primary key,
    entry_date  date         not null,
    paid_by     int          not null,
    category_id int          not null,
    description varchar(80),
    amount      numeric(6,2) not null
);
insert into perf_tx (entry_date, paid_by, category_id, description, amount)
select date '2025-01-01' + floor(random() * 700)::int,
       1 + floor(random() * 2)::int,
       1 + floor(random() * 27)::int,
       'item ' || g,
       round((1 + random() * 499)::numeric, 2)
from generate_series(1, 100000) g;
analyze perf_tx;
select count(*) as rows, min(entry_date) as first_day, max(entry_date) as last_day from perf_tx;   -- expect 100000

-- BLOCK 2: BEFORE any index. Query A = one person, one month (about 2% of the rows). Expect "Seq Scan".
explain (analyze, buffers)
select * from perf_tx
where paid_by = 1 and entry_date >= '2026-03-01' and entry_date < '2026-04-01'
order by entry_date desc;

-- BLOCK 3: BEFORE any index. Query B = one month, totals per category. Expect "Seq Scan" again.
explain (analyze, buffers)
select category_id, sum(amount) from perf_tx
where entry_date >= '2026-03-01' and entry_date < '2026-04-01'
group by category_id;

-- BLOCK 4: create the same kind of indexes the real table has, then refresh statistics
create index ix_perf_paid_by_date on perf_tx (paid_by, entry_date desc);
create index ix_perf_entry_date   on perf_tx (entry_date desc);
analyze perf_tx;

-- BLOCK 5: AFTER. Query A again. Expect "Index Scan" or "Bitmap Index Scan" and a much lower Execution Time.
explain (analyze, buffers)
select * from perf_tx
where paid_by = 1 and entry_date >= '2026-03-01' and entry_date < '2026-04-01'
order by entry_date desc;

-- BLOCK 6: AFTER. Query B again. Expect an index scan on ix_perf_entry_date.
explain (analyze, buffers)
select category_id, sum(amount) from perf_tx
where entry_date >= '2026-03-01' and entry_date < '2026-04-01'
group by category_id;

-- BLOCK 7: when an index does NOT help. paid_by = 1 matches about half of all rows, so the planner
-- correctly stays with a Seq Scan even though an index exists. Good point for the report.
explain (analyze, buffers)
select * from perf_tx where paid_by = 1;

-- BLOCK 8: TRUNCATE does not fire row triggers (a DELETE does). Uses two tiny throwaway tables.
drop table if exists scratch_log;
drop table if exists scratch_demo;
create table scratch_demo (id int primary key, note text);
create table scratch_log  (id serial primary key, deleted_id int, at timestamptz default now());
create or replace function fn_scratch_log() returns trigger language plpgsql as $$
begin insert into scratch_log (deleted_id) values (old.id); return old; end; $$;
create trigger trg_scratch_delete after delete on scratch_demo
for each row execute function fn_scratch_log();
insert into scratch_demo select g, 'row ' || g from generate_series(1, 5) g;

-- BLOCK 8a: DELETE fires the trigger for every row
delete from scratch_demo;
select count(*) as log_rows_after_delete from scratch_log;           -- expect 5

-- BLOCK 8b: refill, then TRUNCATE: the trigger does NOT fire, so the log does not grow
insert into scratch_demo select g, 'row ' || g from generate_series(1, 5) g;
truncate scratch_demo;
select count(*) as log_rows_after_truncate from scratch_log;         -- still 5

-- BLOCK 9: CLEANUP. Removes all scratch objects. Real data is untouched.
drop table if exists perf_tx;
drop table if exists scratch_log;
drop table if exists scratch_demo;
drop function if exists fn_scratch_log();
select count(*) as real_transactions from transactions;              -- expect 181
