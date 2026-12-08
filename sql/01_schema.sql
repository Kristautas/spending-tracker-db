-- 01_schema.sql  (PostgreSQL / Supabase)
-- Shared Spending Tracker: 8 tables, every table has an auto-increment PK.

create table people (
    person_id    int generated always as identity primary key,
    name         varchar(50) not null,
    auth_user_id uuid unique references auth.users(id) on delete set null,
    created_at   timestamptz not null default now(),
    constraint uq_people_name unique (name)
);

-- a person can have several emails (1NF: no multi-valued column)
create table person_emails (
    email_id  int generated always as identity primary key,
    person_id int not null references people(person_id) on delete cascade,
    email     varchar(255) not null,
    constraint ck_email_lower check (email = lower(email)),
    constraint uq_person_emails_email unique (email)
);

create table categories (
    category_id int generated always as identity primary key,
    name        varchar(60) not null,
    kind        varchar(10) not null,            -- which log it belonged to
    type        varchar(10) not null default 'Spending',
    is_active   boolean     not null default true,
    sort_order  smallint    not null default 0,  -- keeps the Setup-tab order
    constraint ck_categories_kind check (kind in ('Food','Household','Other','Income')),
    constraint ck_categories_type check (type in ('Spending','Saving','Income')),
    constraint uq_categories_kind_name unique (kind, name)
);

create table transactions (
    transaction_id  bigint generated always as identity primary key,
    client_id       uuid          not null default gen_random_uuid(),
    entry_date      date          not null default ((now() at time zone 'Europe/Vilnius')::date),
    paid_by         int           not null references people(person_id),
    category_id     int           not null references categories(category_id),
    description     varchar(80)   not null default '',
    amount          numeric(6,2)  not null,
    logged_by       int           references people(person_id),
    origin          varchar(10)   not null default 'app',   -- app | form | sheet | import
    sheet_ref       varchar(20),                            -- informational, e.g. 'Food:row12'
    created_at      timestamptz   not null default now(),
    updated_at      timestamptz   not null default now(),
    constraint uq_transactions_client_id unique (client_id),
    constraint uq_transactions_sheet_ref unique (sheet_ref),
    constraint ck_transactions_amount check (amount > 0 and amount <= 9999.99),
    constraint ck_transactions_origin check (origin in ('app','form','sheet','import'))
);

create table tags (
    tag_id int generated always as identity primary key,
    name   varchar(30) not null,
    constraint uq_tags_name unique (name)
);

create table transaction_tags (                 -- junction table (many-to-many)
    transaction_id bigint not null references transactions(transaction_id) on delete cascade,
    tag_id         int    not null references tags(tag_id) on delete cascade,
    primary key (transaction_id, tag_id)
);

create table audit_log (
    audit_id       bigint generated always as identity primary key,
    transaction_id bigint      not null,         -- no FK: history must survive deletes
    action         varchar(10) not null check (action in ('update','delete')),
    changed_by     int         references people(person_id) on delete set null,
    changed_at     timestamptz not null default now(),
    old_row        jsonb       not null,
    new_row        jsonb
);

create table app_settings (
    setting_id int generated always as identity primary key,
    key        varchar(50)  not null,
    value      varchar(100) not null,
    constraint uq_app_settings_key unique (key)
);

-- Safety: turn on Row Level Security now, with NO policies yet.
-- Result: the public API (anon key) can read/write nothing until the P1 policies exist.
-- The SQL editor and the service_role key bypass RLS, so your own scripts still work.
alter table people           enable row level security;
alter table person_emails    enable row level security;
alter table categories       enable row level security;
alter table transactions     enable row level security;
alter table tags             enable row level security;
alter table transaction_tags enable row level security;
alter table audit_log        enable row level security;
alter table app_settings     enable row level security;
