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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| Customer:   (DEFINED IN sql/tables/customer.sql)
--| -id (uuid. The customer's Supabase login id: the same value as auth.uid() for this
--|      customer. Set by the registration flow from the new auth account; never generated
--|      separately. NO FOREIGN KEY to auth.users (closed decision): when a customer deletes
--|      their account, the login is deleted but the cleared Customer row stays, because old
--|      bills point to its id (CUSTOMER ACCOUNT DELETION RULE). A foreign key would either block
--|      deleting the login or delete the row old bills point to.)
--|   -- Why the login id and not a separate number: the access rules must tell which customer
--|   -- row belongs to the person logged in. With Customer.id = auth.uid(), "your own row" is
--|   -- simply id = auth.uid(). With a separate bigint id, `id = auth.uid()` compares a number
--|   -- with a uuid, Postgres refuses to create the rule, and nothing would link a login to
--|   -- its customer row, so customers would see none of their orders, phones or addresses.
--| -email
--| -name
--| -nickname (varchar(30), nullable. The name other customers see on gift wishes and in
--|            chat, instead of the real name. Required before the customer can make or gift a
--|            wish; the app asks for it the first time.)
--|   -- Why: customers who do not know each other must stay anonymous. The real name, email,
--|   -- phone and address are never shown to other customers; only the nickname and the
--|   -- table number.
--| -theme_id   (varchar(60), nullable. The color theme this customer chose (a file id in
--|              shared/ui/themes/). NULL or an id that no longer exists = the default theme.)
--| -color_mode (ENUM: 'system', 'light', 'dark', NOT NULL, default 'system'.)
--|   -- Why on the account: the choice follows the customer to any phone (same rule as Staff).
--| -is_deleted (boolean, default false. soft-delete: preserves order history, business_customer rows)
--| -deleted_at (timestamp, nullable. filled when is_deleted → true)
--| -created_at (timestamptz, NOT NULL, default now(). When the account was made.)
--|
--| PRIMARY KEY (id)
--|
--| UNIQUE (email) WHERE is_deleted = false   -- email can be reused after account deletion
--|
--| RLS: see policies in RLS section. Staff can only see customers who joined a
--| table or placed an order at their own business (join_table /
--| reservation_order_pending), and never a deleted one. Customer can see own row,
--| and changes it only through cloud functions (RPC ONLY RULE).
--|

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
