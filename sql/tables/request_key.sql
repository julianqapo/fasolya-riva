-- request_key:
-- -id
-- -id_business
-- -request_key
-- -function_name
-- -inputs_hash
-- -result
-- -created_at
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       One row per tap that saved something: the random key the app made for that tap
--                (REQUEST KEY RULE). When "Try again" sends the same key after a lost reply, the
--                function finds it here, saves nothing again and returns the first result.
-- USED BY:       every function that adds rows and takes p_request_key (marked [K] in its
--                sql/rpc/ file), through fn_request_key_begin and fn_request_key_finish; the
--                nightly cleanup.
-- RELATIONSHIPS: business.id → request_key.id_business   (one-to-many)
-- FIELDS:
--   id             (bigint) row number on this server
--   id_business    (bigint) the business the action was for (from the login; for a customer
--                  function, the business the customer is at)
--   request_key    (uuid) the key the app made for the tap
--   function_name  (varchar(60)) the function that saved it, e.g. 'record_payment'
--   inputs_hash    (text) md5 of the function's other inputs, to spot the same key sent with
--                  other values (REQUEST_KEY_REUSED)
--   result         (jsonb) what the function returned the first time; NULL until it finished
--   created_at     (timestamptz) when the first try arrived
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/fn_request_key_begin.sql (inserts, or finds the key), rpc/fn_request_key_finish.sql
--                (saves the result), rpc/cleanup_request_keys.sql (deletes rows older than 2 days)
-- RULES:
--   UNIQUE (id_business, request_key): a key counts once. Why: a retry that arrives while the
--     first try still runs waits on this index; if the first commits, the retry finds the key and
--     saves nothing; if the first failed, its row is gone and the retry runs normally.
--   PRIMARY KEY (id_business, id): the same key shape as every business table.
--   Not synced: a retry always goes to the server that took the first try (agreed 2026-11-22).
--   May be hard-deleted: rows older than 2 days (SOFT-DELETE RULE). Why safe: nobody taps "Try
--     again" two days later. The function owner has DELETE on it for that job only.
--   INDEX (created_at) for the cleanup.
--   RLS on, no policy: no login reads it.

CREATE TABLE public.request_key (
  id            bigserial   NOT NULL,
  id_business   bigint      NOT NULL,
  request_key   uuid        NOT NULL,
  function_name varchar(60) NOT NULL,
  inputs_hash   text        NOT NULL,
  result        jsonb       NULL,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT request_key_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT request_key_key UNIQUE (id_business, request_key),
  -- a business is never deleted
  CONSTRAINT request_key_id_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT
);

CREATE INDEX request_key_created_at_idx ON public.request_key (created_at);
