-- Template for a table file. Copy to sql/tables/<table_name>.sql and fill every section.
-- No section may be left empty: write "none" if it truly has nothing.
--
-- table_name:
-- -id
-- -id_business          (every table that belongs to a business; design notes: BUSINESS ISOLATION RULE)
-- -id_parent_table      (foreign key: id_ + the table it points to)
-- -field_name
--
-- EXISTS ON:
--   both, synced | both, not synced | cloud only | local only.
--   Must match the design notes list WHERE EACH TABLE EXISTS (one group only).
--
-- PURPOSE:
--   What this table stores and why it exists.
--
-- USED BY:
--   Which pages / logic hooks / RPCs read or write it.
--
-- RELATIONSHIPS:
--   parent_table(id_business, id) → this_table(id_business, id_parent_table)   (one-to-many)
--   A link between two business tables always uses both columns (BUSINESS ISOLATION RULE).
--
-- FIELDS:
--   id               (type) what it stores, where the value is used
--   id_business      (bigint) the business this row belongs to
--   id_parent_table  (type) ...
--   field_name       (type) ...
--
-- TRIGGERS:
--   trg_name  BEFORE/AFTER INSERT/UPDATE/DELETE → triggers/fn_name.sql — what it does
--
-- FUNCTIONS:
--   rpc/function_name.sql — reads / writes this table, how
--
-- RULES:
--   Each constraint or business rule, with its why and an example of what breaks without it.

CREATE TABLE table_name (
  id bigint NOT NULL,
  id_business bigint NOT NULL
  -- ...
);
