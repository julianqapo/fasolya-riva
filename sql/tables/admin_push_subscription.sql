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
-- USED BY:       the admin app: admin_save_push_subscription, admin_remove_push_subscription (0379); admin_disable_admin
--                deletes a switched-off admin's devices; the alert sender reads it (admin_alert_batch) and forgets a gone device (admin_alert_done), 0385.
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
-- FUNCTIONS:     rpc/admin_save_push_subscription.sql (insert, update), rpc/admin_remove_push_subscription.sql and
--                rpc/admin_disable_admin.sql (delete); rpc/admin_alert_batch.sql (read),
--                rpc/admin_alert_done.sql (delete a gone device) (0385)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): cloud only, no login has any right on it.
--   No id_business: an admin belongs to no business (NO ID_BUSINESS list).
--   UNIQUE (endpoint): one row per device.
--   CHECK endpoint is an address of a real push service (fn_push_address_ok; PUSH RULE point 9, 0394, NOT VALID). Why: the
--     cloud sends to it itself; any other address would make it knock on somebody else's site.
--   CHECK endpoint at most 2000 characters, p256dh and auth_secret at most 200 (as staff_push_subscription).
--   CHECK language is one of the four app languages.
--   May be hard-deleted: push turned off, the push service says the address is gone, or its admin is switched off
--     (admin_disable_admin) (SOFT-DELETE RULE).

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
    AND pg_catalog.char_length(p256dh) <= 200 AND pg_catalog.char_length(auth_secret) <= 200),
  -- PUSH RULE point 9 (0394, NOT VALID): only a real push service's address; the cloud sends to it itself
  CONSTRAINT admin_push_subscription_address_check CHECK (public.fn_push_address_ok(endpoint))
);
ALTER TABLE public.admin_push_subscription ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
