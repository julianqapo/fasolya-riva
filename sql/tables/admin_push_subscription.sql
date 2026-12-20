-- admin_push_subscription:
-- -id
-- -id_admin_user
-- -endpoint
-- -p256dh
-- -auth_secret
-- -language
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Where to send a push notification to an admin's phone or computer when an admin_alert is raised (owner,
--                2026-12-20: "notification on the app as well and email"). Like staff_push_subscription, for admins.
--                Why its own table: an admin is no business's staff, and staff_push_subscription needs a business.
-- USED BY:       the admin app (turning notifications on and off: to come); the alert sender reads it.
--                Until those functions are built, no function writes it.
-- RELATIONSHIPS: admin_user.id → admin_push_subscription.id_admin_user (one-to-many)
-- FIELDS:
--   id             (bigint) row number
--   id_admin_user  (bigint) the admin
--   endpoint       (text) the push service address of that device
--   p256dh         (text) the device's public key
--   auth_secret    (text) the device's push secret
--   language       (varchar(3)) en | ar | syr | ku, for the notification text
--   created_at     (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     none yet (the admin app and the alert sender, to come)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): cloud only, no login has any right on it.
--   No id_business: an admin belongs to no business (NO ID_BUSINESS list).
--   UNIQUE (endpoint): one row per device.
--   CHECK endpoint at most 2000 characters, p256dh and auth_secret at most 200 (as staff_push_subscription).
--   CHECK language is one of the four app languages.
--   May be hard-deleted: push turned off, or the push service says the address is gone (SOFT-DELETE RULE).
--   A switched-off admin's devices get nothing: the sender reads only admins with disabled_at NULL.

CREATE TABLE public.admin_push_subscription (
  id             bigserial   NOT NULL,
  id_admin_user  bigint      NOT NULL,
  endpoint       text        NOT NULL,
  p256dh         text        NOT NULL,
  auth_secret    text        NOT NULL,
  language       varchar(3)  NOT NULL,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT admin_push_subscription_pkey PRIMARY KEY (id),
  CONSTRAINT admin_push_subscription_endpoint_key UNIQUE (endpoint),
  CONSTRAINT admin_push_subscription_admin_fkey FOREIGN KEY (id_admin_user) REFERENCES public.admin_user (id) ON DELETE RESTRICT,
  CONSTRAINT admin_push_subscription_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku')),
  CONSTRAINT admin_push_subscription_size_check CHECK (pg_catalog.char_length(endpoint) <= 2000
    AND pg_catalog.char_length(p256dh) <= 200 AND pg_catalog.char_length(auth_secret) <= 200)
);
ALTER TABLE public.admin_push_subscription ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
