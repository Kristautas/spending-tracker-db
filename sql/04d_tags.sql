-- 04d_tags.sql  many-to-many demo data: tag existing transactions by category rules.
-- Safe to re-run (on conflict do nothing). Contains no personal data.
-- Some categories get TWO tags, so one transaction can have several tags and one tag many transactions.

insert into transaction_tags (transaction_id, tag_id)
select t.transaction_id, g.tag_id
from transactions t
join categories c on c.category_id = t.category_id
join (values
    ('Food',      'Maisto produktai',          'groceries'),
    ('Food',      'Restoranai ir kavinės',     'eating out'),
    ('Household', 'Nuoma',                     'recurring'),
    ('Household', 'Komunalai',                 'recurring'),
    ('Household', 'Mokesčiai ir prenumeratos', 'recurring'),
    ('Household', 'Mokesčiai ir prenumeratos', 'subscription'),
    ('Other',     'Sporto narystės',           'recurring'),
    ('Other',     'Sporto narystės',           'subscription'),
    ('Other',     'Dovanos',                   'gift'),
    ('Other',     'Transportas',               'transport'),
    ('Other',     'Sveikata ir vaistai',       'health')
) as r(kind, category, tag) on r.kind = c.kind and r.category = c.name
join tags g on g.name = r.tag
on conflict do nothing;

-- every Saving-type category gets the 'savings' tag
insert into transaction_tags (transaction_id, tag_id)
select t.transaction_id, g.tag_id
from transactions t
join categories c on c.category_id = t.category_id and c.type = 'Saving'
cross join (select tag_id from tags where name = 'savings') g
on conflict do nothing;

-- check: how many transactions per tag
select g.name as tag, count(*) as transactions
from transaction_tags tt join tags g on g.tag_id = tt.tag_id
group by g.name order by transactions desc;