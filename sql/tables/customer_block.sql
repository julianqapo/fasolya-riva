-- customer_block:
-- -id
-- -id_customer_blocker
-- -id_customer_blocked
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One customer blocked another from chat, in every restaurant, until the blocker
--                unblocks them. The blocked person is not told.
-- USED BY:       block_customer, unblock_customer, list_my_blocks, request_chat, list_people_here.
-- RELATIONSHIPS: none (no id_business: a block applies everywhere; customer ids without foreign keys)
-- FIELDS:
--   id                   (bigint) row number
--   id_customer_blocker  (uuid) who blocked
--   id_customer_blocked  (uuid) who is blocked
--   created_at           (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/block_customer.sql, rpc/unblock_customer.sql, rpc/list_my_blocks.sql,
--                rpc/delete_customer_account.sql
-- RULES:
--   UNIQUE (blocker, blocked); CHECK not yourself.
--   May be hard-deleted on unblock or account deletion.
--   RLS: the blocker reads their own rows.

CREATE TABLE public.customer_block (
  id                  bigserial   NOT NULL,
  id_customer_blocker uuid        NOT NULL,
  id_customer_blocked uuid        NOT NULL,
  created_at          timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_block_pkey PRIMARY KEY (id),
  CONSTRAINT customer_block_pair_key UNIQUE (id_customer_blocker, id_customer_blocked),
  CONSTRAINT customer_block_not_self_check CHECK (id_customer_blocker <> id_customer_blocked)
);

CREATE INDEX customer_block_blocked_idx ON public.customer_block (id_customer_blocked);
