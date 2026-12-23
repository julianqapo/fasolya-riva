-- customer_push_subscription:
-- -id
-- -id_customer
-- -endpoint
-- -p256dh
-- -auth_secret
-- -language
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Where to send Web Push notifications to a customer's device (order done, order
--                cancelled). No id_business: it belongs to the customer's account (NO ID_BUSINESS line).
-- USED BY:       the customer app (save_push_subscription, remove_push_subscription with p_app 'customer', 0080: one login can
--                use both apps, ONE LOGIN TWO APPS RULE); the push sender.
-- RELATIONSHIPS: customer(id) → customer_push_subscription(id_customer)
-- FIELDS:
--   id           (bigint) row number
--   id_customer  (uuid) the customer
--   endpoint     (text) the push service address of that device
--   p256dh       (text) the device's public key
--   auth_secret  (text) the device's push secret
--   language     (varchar(3)) en | ar | syr | ku
--   created_at   (timestamptz)
-- TRIGGERS:      trg_customer_push_subscription_keep_ten  AFTER INSERT OR UPDATE OF id_customer → triggers/fn_push_keep_ten_devices.sql: at most 10 devices
--                a person, a new one takes the oldest one's place (PUSH RULE point 9, 0394)
-- FUNCTIONS:     rpc/save_push_subscription.sql, rpc/remove_push_subscription.sql, rpc/save_push_subscription_server.sql
--                (a staff device takes over the endpoint: its customer row goes, 0184),
--                rpc/delete_customer_account.sql (removes them), rpc/push_batch.sql (reads the devices),
--                rpc/push_done.sql, rpc/push_later.sql (forget a device the push service says is gone)
-- RULES:
--   CHECK endpoint is an address of a real push service (fn_push_address_ok; PUSH RULE point 9, 0394, NOT VALID). Why: the
--     cloud sends to it itself; any other address would make it knock on somebody else's site.
--   CHECK endpoint at most 2000 characters, p256dh and auth_secret at most 200 (INPUT SIZE RULE, 0083, NOT VALID). Why: the
--     device sends them, so anyone can; a real push address is a few hundred characters.
--   At most 10 rows a person (the trigger above).
--   UNIQUE (endpoint). CHECK language.
--   May be hard-deleted: push off, address gone, or account deleted.
--   RLS: the customer reads their own rows.

CREATE TABLE public.customer_push_subscription (
  id          bigserial   NOT NULL,
  id_customer uuid        NOT NULL,
  endpoint    text        NOT NULL,
  p256dh      text        NOT NULL,
  auth_secret text        NOT NULL,
  language    varchar(3)  NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_push_subscription_pkey PRIMARY KEY (id),
  CONSTRAINT customer_push_subscription_endpoint_key UNIQUE (endpoint),
  CONSTRAINT customer_push_subscription_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_push_subscription_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku')),
  -- INPUT SIZE RULE (0083, NOT VALID): the device sends them; a real push address is a few hundred characters
  CONSTRAINT customer_push_subscription_size_check CHECK (pg_catalog.char_length(endpoint) <= 2000 AND pg_catalog.char_length(p256dh) <= 200
    AND pg_catalog.char_length(auth_secret) <= 200),
  -- PUSH RULE point 9 (0394, NOT VALID): only a real push service's address; the cloud sends to it itself
  CONSTRAINT customer_push_subscription_address_check CHECK (public.fn_push_address_ok(endpoint))
);
