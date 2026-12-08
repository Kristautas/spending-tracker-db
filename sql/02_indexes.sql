-- 02_indexes.sql  (non-unique indexes; unique ones already come from the UQ constraints)
create index ix_transactions_entry_date     on transactions (entry_date desc);
create index ix_transactions_paid_by_date   on transactions (paid_by, entry_date desc);
create index ix_transactions_category_date  on transactions (category_id, entry_date desc);
create index ix_transactions_logged_by      on transactions (logged_by);
create index ix_transaction_tags_tag        on transaction_tags (tag_id);
create index ix_audit_log_transaction       on audit_log (transaction_id, changed_at desc);
