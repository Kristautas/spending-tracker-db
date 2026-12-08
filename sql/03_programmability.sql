-- 03_programmability.sql  (views, function, procedure, triggers)

-- ---------- Views ----------
-- 3-table view (transactions + people + categories)
create view v_transaction_details with (security_invoker = true) as
select t.transaction_id, t.sheet_ref, t.entry_date, t.amount, t.description,
       p.name as paid_by, c.name as category, c.kind, c.type
from transactions t
join people     p on p.person_id   = t.paid_by
join categories c on c.category_id = t.category_id;

-- one grouped view powers both the app summary and the reporting sheet
create view v_monthly_totals with (security_invoker = true) as
select date_trunc('month', t.entry_date)::date as month,
       c.kind, c.type, c.name as category, p.name as paid_by,
       sum(t.amount) as total, count(*) as entries
from transactions t
join categories c on c.category_id = t.category_id
join people p     on p.person_id   = t.paid_by
group by 1,2,3,4,5;

-- ---------- Function ----------
create or replace function fn_month_total(p_year int, p_month int, p_person_id int default null)
returns numeric language sql stable as $$
    select coalesce(sum(t.amount), 0)
    from transactions t join categories c on c.category_id = t.category_id
    where c.kind <> 'Income' and c.type = 'Spending'
      and t.entry_date >= make_date(p_year, p_month, 1)
      and t.entry_date <  make_date(p_year, p_month, 1) + interval '1 month'
      and (p_person_id is null or t.paid_by = p_person_id);
$$;

-- ---------- Procedure ----------
create or replace procedure sp_add_transaction(
    p_client_id uuid, p_date date, p_paid_by int, p_category_id int,
    p_description varchar, p_amount numeric, p_logged_by int default null)
language plpgsql as $$
begin
    insert into transactions (client_id, entry_date, paid_by, category_id, description, amount, logged_by)
    values (p_client_id, p_date, p_paid_by, p_category_id, left(trim(p_description),80), p_amount, p_logged_by)
    on conflict (client_id) do nothing;
end; $$;

-- ---------- Triggers ----------
create or replace function fn_touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end; $$;

create trigger trg_transactions_touch before update on transactions
for each row execute function fn_touch_updated_at();

-- audit trail (replaces the hidden Audit sheet). The app writes as an authenticated user, so auth.uid()
-- identifies who changed what; service_role writes (reconcile) are logged with changed_by = null.
create or replace function fn_audit_transaction() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_person int;
begin
    v_person := (select person_id from people where auth_user_id = auth.uid());
    if tg_op = 'UPDATE' then
        insert into audit_log (transaction_id, action, changed_by, old_row, new_row)
        values (old.transaction_id, 'update', v_person, to_jsonb(old), to_jsonb(new));
        return new;
    else
        insert into audit_log (transaction_id, action, changed_by, old_row, new_row)
        values (old.transaction_id, 'delete', v_person, to_jsonb(old), null);
        return old;
    end if;
end; $$;

create trigger trg_transactions_audit after update or delete on transactions
for each row execute function fn_audit_transaction();
