-- 08_bulk_dml_transactions.sql
-- Covers the brief items that 05 (single-row demo) does not: multi-row INSERT, conditional bulk UPDATE,
-- UPDATE ... FROM, manual transactions (COMMIT and ROLLBACK), conditional DELETE, pagination, RIGHT JOIN.
-- Run ONE BLOCK AT A TIME (select the block, press Run). Blocks 1-6 and 8 touch only rows whose
-- description starts with 'DEMO bulk' and two throwaway categories 'DEMO A' / 'DEMO B'.
-- Block 7 is read-only and can be run at any time. Run block 8 (cleanup) last.

-- BLOCK 1: multi-row INSERT with INSERT ... SELECT (5 rows: 10, 20, 30, 40, 50)
insert into transactions (entry_date, paid_by, category_id, description, amount)
select current_date - n,
       (select person_id   from people     where name = 'Kristautas'),
       (select category_id from categories where kind = 'Other' and name = 'Dovanos'),
       'DEMO bulk ' || n,
       n * 10
from generate_series(1, 5) as n;

select count(*) as demo_rows                       -- expect 5
from transactions where description like 'DEMO bulk %';


-- BLOCK 2: conditional bulk UPDATE (3 rows change; the audit trigger logs 3 'update' rows)
update transactions
set amount = round(amount * 1.10, 2)
where description like 'DEMO bulk %' and amount >= 30;

select description, amount                         -- expect 10, 20, 33, 44, 55
from transactions where description like 'DEMO bulk %'
order by description;


-- BLOCK 3: UPDATE ... FROM (take values from another table): the two cheapest rows move to the other person
update transactions t
set paid_by = p.person_id, logged_by = p.person_id
from people p
where p.name = 'Aleksandra'
  and t.description like 'DEMO bulk %'
  and t.amount < 30;

select p.name as paid_by, count(*) as entries      -- expect Aleksandra 2, Kristautas 3
from transactions t join people p on p.person_id = t.paid_by
where t.description like 'DEMO bulk %'
group by p.name order by p.name;


-- BLOCK 4: two throwaway categories, and the two cheapest demo rows go into 'DEMO A'
insert into categories (name, kind, type) values ('DEMO A', 'Other', 'Spending'), ('DEMO B', 'Other', 'Spending');

update transactions
set category_id = (select category_id from categories where kind = 'Other' and name = 'DEMO A')
where description like 'DEMO bulk %' and amount < 30;

select c.name, count(t.transaction_id) as uses     -- expect DEMO A 2, DEMO B 0
from categories c left join transactions t on t.category_id = c.category_id
where c.name like 'DEMO %'
group by c.name order by c.name;


-- BLOCK 5: manual transaction that COMMITs: merge category A into B and deactivate A (all or nothing)
begin;
update transactions
set category_id = (select category_id from categories where kind = 'Other' and name = 'DEMO B')
where category_id = (select category_id from categories where kind = 'Other' and name = 'DEMO A');

update categories set is_active = false where kind = 'Other' and name = 'DEMO A';
commit;

select c.name, c.is_active, count(t.transaction_id) as uses   -- expect DEMO A false 0, DEMO B true 2
from categories c left join transactions t on t.category_id = c.category_id
where c.name like 'DEMO %'
group by c.name, c.is_active order by c.name;


-- BLOCK 6a: note the numbers before the rollback demo
select count(*) as demo_rows, sum(amount) as demo_total   -- expect 5 and 162.00
from transactions where description like 'DEMO bulk %';

-- BLOCK 6b: manual transaction that ROLLBACKs: the delete is undone, and so are its audit_log rows
begin;
delete from transactions where description like 'DEMO bulk %';
rollback;

select count(*) as demo_rows_after_rollback, sum(amount) as demo_total_after_rollback   -- same as 6a
from transactions where description like 'DEMO bulk %';


-- BLOCK 7 (read-only, any time): pagination, RIGHT JOIN
-- Page 2 with 10 rows per page (OFFSET paging; the stable order needs a tie-breaker)
select * from v_transaction_details
order by entry_date desc, transaction_id desc
limit 10 offset 10;

-- Keyset alternative for deep pages: continue after the last row of the previous page (replace the two values)
-- select * from v_transaction_details
-- where (entry_date, transaction_id) < ('2026-11-20', 150)
-- order by entry_date desc, transaction_id desc limit 10;

-- RIGHT JOIN: every tag, even a tag with no transactions (count is 0)
select tg.name as tag, count(tt.transaction_id) as uses
from transaction_tags tt right join tags tg on tg.tag_id = tt.tag_id
group by tg.name
order by uses desc, tg.name;


-- BLOCK 8: cleanup (conditional DELETEs). Run last. Expect 181 at the end.
delete from transactions where description like 'DEMO bulk %';
delete from categories   where kind = 'Other' and name in ('DEMO A', 'DEMO B');
delete from audit_log    where old_row ->> 'description' like 'DEMO bulk %';

select (select count(*) from transactions) as real_transactions_still_there;   -- expect 181
