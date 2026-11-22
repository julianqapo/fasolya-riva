-- customer:
-- -id
-- -email
-- -name
-- -nickname
-- -theme_id
-- -color_mode
-- -is_deleted
-- -deleted_at
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       A customer's app account, shared by every business (one login for all of them).
--                Its id is the customer's Supabase login id. Deleting the account erases the
--                personal data and keeps the row, because old bills point to its id
--                (CUSTOMER ACCOUNT DELETION RULE).
-- USED BY:       the customer app (register_customer, update_my_profile, delete_customer_account);
--                staff see customers who joined or ordered at their business (RLS).
-- RELATIONSHIPS:
--   customer(id) → customer_contact(id_customer), customer_location(id_customer),
--     customer_push_subscription(id_customer)   (one-to-many, with foreign keys: all cloud only)
--   customer(id) → the uuid id_customer columns of tables on both servers, WITHOUT foreign keys
--     (CUSTOMER ID RULE)
-- FIELDS:
--   id          (uuid) = auth.uid() of this customer; no foreign key to auth.users
--   email       (varchar(320)) NULL after the account is deleted
--   name        (varchar(200)) NULL after the account is deleted
--   nickname    (varchar(30)) what other customers see on gift wishes and in chat
--   theme_id    (varchar(60)) chosen theme; NULL = default
--   color_mode  (color_mode)
--   is_deleted  (boolean) true = the account was deleted
--   deleted_at  (timestamptz)
--   created_at  (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/register_customer.sql, rpc/update_my_profile.sql, rpc/delete_customer_account.sql,
--                rpc/request_chat.sql and rpc/block_customer.sql (lock two rows, smaller id first)
-- RULES:
--   UNIQUE (email) WHERE NOT is_deleted: the email is free again after deletion.
--   CHECK a deleted account keeps no name, email or nickname.
--   CHECK nickname is 1–30 characters when set.
--   Never hard-deleted (SOFT-DELETE RULE); no login writes it directly.

CREATE TABLE public.customer (
  id         uuid         NOT NULL,
  email      varchar(320) NULL,
  name       varchar(200) NULL,
  nickname   varchar(30)  NULL,
  theme_id   varchar(60)  NULL,
  color_mode public.color_mode NOT NULL DEFAULT 'system',
  is_deleted boolean      NOT NULL DEFAULT false,
  deleted_at timestamptz  NULL,
  created_at timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_pkey PRIMARY KEY (id),
  CONSTRAINT customer_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT customer_erased_check CHECK (NOT is_deleted OR (email IS NULL AND name IS NULL AND nickname IS NULL)),
  CONSTRAINT customer_nickname_check CHECK (nickname IS NULL OR pg_catalog.char_length(nickname) BETWEEN 1 AND 30)
);

CREATE UNIQUE INDEX customer_email_key ON public.customer (email) WHERE NOT is_deleted AND email IS NOT NULL;
