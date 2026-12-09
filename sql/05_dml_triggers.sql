-- 05_dml_triggers.sql
-- Insert / update / delete + trigger demo on ONE throwaway row (client_id below). Real data is never touched.
-- HOW TO RUN: select ONE block (from its "-- BLOCK" line to its last semicolon) and press Run.
-- The editor shows only the last result of what you run, so run the blocks one at a time, in order.
-- Note: in the SQL Editor you are the postgres role, so auth.uid() is null and audit.changed_by is null.
-- When the app writes as a logged-in person, changed_by holds that person's id.

-- BLOCK 1: insert through the procedure, twice with the same client_id (second call must be a no-op)
-- (PostgreSQL does not allow subqueries inside CALL, so the ids are looked up in a DO block first)
do $$
declare
    v_person int;
    v_cat    int;
begin
    select person_id   into v_person from people     where name = 'Kristautas';
    select category_id into v_cat    from categories where kind = 'Other' and name = 'Dovanos';
    call sp_add_transaction('11111111-1111-4111-8111-111111111111', current_date, v_person, v_cat, 'DEMO gift', 25.00);
    call sp_add_transaction('11111111-1111-4111-8111-111111111111', current_date, v_person, v_cat, 'DEMO gift', 25.00);
end $$;
select count(*) as rows_with_this_client_id   -- expect 1
from transactions where client_id = '11111111-1111-4111-8111-111111111111';

-- BLOCK 2: many-to-many: attach two tags to the demo row
insert into transaction_tags (transaction_id, tag_id)
select t.transaction_id, g.tag_id
from transactions t cross join tags g
where t.client_id = '11111111-1111-4111-8111-111111111111' and g.name in ('gift', 'recurring');
select t.description, g.name as tag
from transactions t
join transaction_tags tt on tt.transaction_id = t.transaction_id
join tags g on g.tag_id = tt.tag_id
where t.client_id = '11111111-1111-4111-8111-111111111111';   -- expect 2 rows

-- BLOCK 3: update -> updated_at trigger + audit trigger
update transactions set amount = 12.50, description = 'DEMO gift (edited)'
where client_id = '11111111-1111-4111-8111-111111111111';
select description, amount, created_at, updated_at,
       updated_at > created_at as updated_at_moved      -- expect true
from transactions where client_id = '11111111-1111-4111-8111-111111111111';

-- BLOCK 4: what the audit trail recorded for that update
select action, changed_by,
       old_row->>'amount' as old_amount, new_row->>'amount' as new_amount,
       old_row->>'description' as old_description, new_row->>'description' as new_description
from audit_log
where old_row->>'client_id' = '11111111-1111-4111-8111-111111111111'
order by audit_id;                                      -- expect 1 row: update, 25.00 -> 12.50

-- BLOCK 5: constraint test. This MUST fail with: violates check constraint "ck_transactions_amount"
update transactions set amount = 0 where client_id = '11111111-1111-4111-8111-111111111111';

-- BLOCK 6: delete -> audit keeps the old row, the tag links cascade away
delete from transactions where client_id = '11111111-1111-4111-8111-111111111111';
select
  (select count(*) from transactions     where client_id = '11111111-1111-4111-8111-111111111111') as transactions_left,  -- 0
  (select count(*) from transaction_tags where tag_id in (select tag_id from tags where name in ('gift','recurring'))
        and transaction_id not in (select transaction_id from transactions))                         as orphan_tag_links,   -- 0
  (select count(*) from audit_log where old_row->>'client_id' = '11111111-1111-4111-8111-111111111111') as audit_rows;     -- 2 (update + delete)

-- BLOCK 7: the audit history survives the delete (no FK on purpose)
select action, old_row->>'description' as description, old_row->>'amount' as amount, changed_at
from audit_log
where old_row->>'client_id' = '11111111-1111-4111-8111-111111111111'
order by audit_id;

-- BLOCK 8: cleanup, removes the demo's audit rows so your history stays clean. Run only when finished.
delete from audit_log where old_row->>'client_id' = '11111111-1111-4111-8111-111111111111';
select count(*) as real_transactions_still_there from transactions;   -- expect 181