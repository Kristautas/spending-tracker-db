-- 04_seed.sql  (multi-row INSERTs; run after 01-03, before 04a/04b)

insert into people (name) values
    ('Aleksandra'),
    ('Kristautas');

insert into categories (kind, name, type, sort_order) values
    ('Food', 'Maisto produktai', 'Spending', 1),
    ('Food', 'Restoranai ir kavinės', 'Spending', 2),
    ('Food', 'Užkandžiai', 'Spending', 3),
    ('Food', 'Alkoholis', 'Spending', 4),
    ('Food', 'Kitas maistas', 'Spending', 5),
    ('Household', 'Nuoma', 'Spending', 1),
    ('Household', 'Komunalai', 'Spending', 2),
    ('Household', 'Apranga', 'Spending', 3),
    ('Household', 'Namų reikmenys', 'Spending', 4),
    ('Household', 'Remontas ir priežiūra', 'Spending', 5),
    ('Household', 'Baldai ir įrenginiai', 'Spending', 6),
    ('Household', 'Mokesčiai ir prenumeratos', 'Spending', 7),
    ('Household', 'Kita', 'Spending', 8),
    ('Other', 'Transportas', 'Spending', 1),
    ('Other', 'Sveikata ir vaistai', 'Spending', 2),
    ('Other', 'Dovanos', 'Spending', 3),
    ('Other', 'Pramogos', 'Spending', 4),
    ('Other', 'Sporto narystės', 'Spending', 5),
    ('Other', 'Taupymas', 'Saving', 6),
    ('Other', 'Investicijos', 'Saving', 7),
    ('Other', 'Įvairios išlaidos', 'Spending', 8),
    ('Other', 'Asmeniniai pirkiniai', 'Spending', 9),
    ('Income', 'Atlyginimas', 'Income', 1),
    ('Income', 'Freelance / Contract', 'Income', 2),
    ('Income', 'Bonusas', 'Income', 3),
    ('Income', 'Stipendija', 'Income', 4),
    ('Income', 'Kitos įplaukos', 'Income', 5);

insert into tags (name) values
    ('groceries'),
    ('eating out'),
    ('recurring'),
    ('gift'),
    ('subscription'),
    ('savings'),
    ('transport'),
    ('health');

insert into app_settings (key, value) values
    ('even_tolerance', '0.1');
