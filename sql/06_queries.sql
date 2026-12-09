-- 06_queries.sql  read-only queries (nothing is changed). Run ONE query at a time: select it and press Run.
-- Covers: 3-table join view, grouped view, user function, conditional aggregation, ranking, many-to-many,
-- correlated subquery, window functions, CTE, anti-join.

-- Q1  3-table join through the view (transactions + people + categories)
select * from v_transaction_details order by entry_date desc, transaction_id desc limit 10;

-- Q2  spending per month and kind, from the grouped view (income and savings excluded)
select month, kind, sum(total) as spent, sum(entries) as entries
from v_monthly_totals
where type = 'Spending'
group by month, kind
order by month, kind;

-- Q3  user-defined function: spending in a month, for everyone and per person
select fn_month_total(2026, 11) as november_all,
       fn_month_total(2026, 11, (select person_id from people where name = 'Aleksandra')) as november_aleksandra,
       fn_month_total(2026, 11, (select person_id from people where name = 'Kristautas')) as november_kristautas;

-- Q4  conditional aggregation: who paid how much per month (spending only)
select month,
       sum(total) filter (where paid_by = 'Aleksandra') as aleksandra,
       sum(total) filter (where paid_by = 'Kristautas') as kristautas,
       sum(total) as together
from v_monthly_totals
where type = 'Spending'
group by month
order by month;

-- Q5  top 5 spending categories of all time, with their share of total spending
select category, kind, sum(total) as spent,
       round(100 * sum(total) / sum(sum(total)) over (), 1) as pct_of_spending
from v_monthly_totals
where type = 'Spending'
group by category, kind
order by spent desc
limit 5;

-- Q6  many-to-many: transactions and money per tag
select g.name as tag, count(*) as transactions, sum(t.amount) as total
from tags g
join transaction_tags tt on tt.tag_id = g.tag_id
join transactions t      on t.transaction_id = tt.transaction_id
group by g.name
order by total desc;

-- Q6b  many-to-many the other way: transactions that carry more than one tag, tags listed in one cell
select t.entry_date, t.description, t.amount, string_agg(g.name, ', ' order by g.name) as tags
from transactions t
join transaction_tags tt on tt.transaction_id = t.transaction_id
join tags g              on g.tag_id = tt.tag_id
group by t.transaction_id, t.entry_date, t.description, t.amount
having count(*) > 1
order by t.entry_date desc;

-- Q7  correlated subquery: purchases more than 3x the average of their own category
select d.entry_date, d.category, d.description, d.amount
from transactions t
join v_transaction_details d on d.transaction_id = t.transaction_id
where d.type = 'Spending'
  and t.amount > 3 * (select avg(t2.amount) from transactions t2 where t2.category_id = t.category_id)
order by d.amount desc;

-- Q8  window functions: running total inside each month for Food, plus rank of the day's size within the month
select entry_date, description, amount,
       sum(amount)  over (partition by date_trunc('month', entry_date) order by entry_date, transaction_id) as running_in_month,
       rank()       over (partition by date_trunc('month', entry_date) order by amount desc)                as size_rank_in_month
from v_transaction_details
where kind = 'Food'
order by entry_date, transaction_id;

-- Q9  CTE: who paid more than an even split of all spending, and by how much
with spend as (
    select p.name, sum(t.amount) as total
    from transactions t
    join people p     on p.person_id   = t.paid_by
    join categories c on c.category_id = t.category_id
    where c.type = 'Spending'
    group by p.name
)
select name, total,
       round(avg(total) over (), 2)         as even_share,
       round(total - avg(total) over (), 2) as over_under
from spend
order by name;

-- Q10  anti-join: active categories never used so far
select c.kind, c.name
from categories c
left join transactions t on t.category_id = c.category_id
where t.transaction_id is null and c.is_active
order by c.kind, c.sort_order;

-- Q11  five aggregate functions per month: COUNT, SUM, AVG, MIN and MAX
select date_trunc('month', t.entry_date)::date as month,
       count(*)                as entries,
       sum(t.amount)           as total,
       round(avg(t.amount), 2) as avg_entry,
       min(t.amount)           as smallest,
       max(t.amount)           as largest
from transactions t
join categories c on c.category_id = t.category_id
where c.kind <> 'Income'
group by date_trunc('month', t.entry_date)
order by month desc;

-- Q12  category/person combinations over 50, with mixed sort order
select c.kind, c.name as category, p.name as paid_by, count(*) as entries, sum(t.amount) as total
from transactions t
join categories c on c.category_id = t.category_id
join people p     on p.person_id = t.paid_by
group by c.kind, c.name, p.name
having sum(t.amount) > 50
order by c.kind asc, total desc;
