-- staff_push_subscription:
-- -id
-- -id_business
-- -id_staff
-- -endpoint
-- -p256dh
-- -auth_secret
-- -language
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Where to send Web Push notifications to a staff member's device (new online
--                order, order done). Push is sent from the cloud (CLAUDE.md section 8).
-- USED BY:       the staff app (save_push_subscription, remove_push_subscription with p_app 'staff', 0080); the cloud's
--                push sender.
-- RELATIONSHIPS: staff(id_business, id) → staff_push_subscription(id_business, id_staff)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_staff     (bigint) the staff member
--   endpoint     (text) the push service address of that device
--   p256dh       (text) the device's public key
--   auth_secret  (text) the device's push secret
--   language     (varchar(3)) en | ar | syr | ku, for the notification text
--   created_at   (timestamptz)
-- TRIGGERS:      trg_staff_push_subscription_keep_ten  AFTER INSERT OR UPDATE OF id_business, id_staff → triggers/fn_push_keep_ten_devices.sql: at most 10 devices
--                a person, a new one takes the oldest one's place (PUSH RULE point 9, 0394)
-- FUNCTIONS:     rpc/save_push_subscription.sql, rpc/remove_push_subscription.sql, rpc/save_push_subscription_server.sql and
--                rpc/remove_push_subscription_server.sql (a hybrid tablet's, passed on by its shop PC, 0184),
--                rpc/push_batch.sql (reads the devices),
--                rpc/push_done.sql, rpc/push_later.sql (forget a device the push service says is gone)
-- RULES:
--   CHECK endpoint is an address of a real push service (fn_push_address_ok; PUSH RULE point 9, 0394, NOT VALID). Why: the
--     cloud sends to it itself; any other address would make it knock on somebody else's site.
--   CHECK endpoint at most 2000 characters, p256dh and auth_secret at most 200 (INPUT SIZE RULE, 0083, NOT VALID). Why: the
--     device sends them; a real push address is a few hundred characters.
--   At most 10 rows a person (the trigger above).
--   UNIQUE (endpoint): one row per device.
--   CHECK language is one of the four app languages.
--   May be hard-deleted: push turned off, or the push service says the address is gone.
--   RLS: a staff member reads their own rows. Rows that arrive by sync (hybrid) still make their notifications: the
--     cloud's push triggers run for sync pushes too (PUSH RULE, 0150).

CREATE TABLE public.staff_push_subscription (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  id_staff    bigint      NOT NULL,
  endpoint    text        NOT NULL,
  p256dh      text        NOT NULL,
  auth_secret text        NOT NULL,
  language    varchar(3)  NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT staff_push_subscription_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT staff_push_subscription_endpoint_key UNIQUE (endpoint),
  CONSTRAINT staff_push_subscription_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT staff_push_subscription_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku')),
  -- INPUT SIZE RULE (0083, NOT VALID): the device sends them; a real push address is a few hundred characters
  CONSTRAINT staff_push_subscription_size_check CHECK (pg_catalog.char_length(endpoint) <= 2000 AND pg_catalog.char_length(p256dh) <= 200
    AND pg_catalog.char_length(auth_secret) <= 200),
  -- PUSH RULE point 9 (0394, NOT VALID): only a real push service's address; the cloud sends to it itself
  CONSTRAINT staff_push_subscription_address_check CHECK (public.fn_push_address_ok(endpoint))
);
