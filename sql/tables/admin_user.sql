-- admin_user:
-- -id
-- -id_auth_user
-- -email
-- -created_at
-- -disabled_at
-- -deleted_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The people who may open the admin app (Fasolya's own team, never a business's owner or staff). Every admin
--                function checks this table first: the login's id_auth_user must be here with disabled_at NULL.
--                Why a table and not a claim in the login: a claim lives until the login expires; a row switched off here
--                stops the admin at their next call. Example: a developer leaves; disabled_at is set and the admin app
--                refuses them at once, though their login is still valid for an hour.
-- USED BY:       every admin function, through fn_admin_login (reads it); admin_sign_in (links the login the first
--                time); admin_add_admin, admin_disable_admin and admin_delete_admin (write it, each with an admin_action row);
--                admin_list_admins.
--                The first admin, support@fasolya.com, is written by migration 0379 (owner, 2026-12-20).
-- RELATIONSHIPS: admin_user.id → admin_action.id_admin_user (one-to-many)
--                admin_user.id → admin_alert_email.id_admin_user_added, id_admin_user_removed (one-to-many)
--                admin_user.id → admin_push_subscription.id_admin_user (one-to-many)
-- FIELDS:
--   id            (bigint) row number
--   id_auth_user  (uuid, NULL until the admin first signs in) the admin's Supabase login (email code, like an owner's),
--                 linked by admin_sign_in when the email's code is entered (0379). No foreign key to auth.users, as
--                 customer has none (CUSTOMER ID RULE): the test databases have no auth schema.
--   email         (text) the admin's email, lower case, shown as "who did it" on admin_action
--   created_at    (timestamptz) when the admin was added
--   disabled_at   (timestamptz, NULL while the admin may sign in) when the admin was switched off, or deleted
--   deleted_at    (timestamptz, NULL unless deleted, 0391) when the admin was deleted (admin_delete_admin): gone from the
--                 admin app's list, refused like a switched-off admin (disabled_at is set with it). The row stays, so
--                 admin_action still says who did what. Added again with the same email, the row is used again
--                 (admin_add_admin clears both).
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/fn_admin_login.sql (reads), rpc/admin_sign_in.sql (links id_auth_user), rpc/admin_add_admin.sql,
--                rpc/admin_disable_admin.sql, rpc/admin_delete_admin.sql (write), rpc/admin_list_admins.sql (reads);
--                admin_list_alert_emails (reads the email)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): an admin table's name starts with admin_, it is cloud only, and no login has any right
--     on it (RLS on, no policy, no grant): only admin functions read or write it.
--   No id_business: an admin belongs to Fasolya, not to a business (BUSINESS ISOLATION RULE, NO ID_BUSINESS list).
--   UNIQUE (id_auth_user) and UNIQUE (email): one row per person (rows not signed in yet have no login: NULLs never clash). Why: two rows for one login would let one stay on after
--     the other was switched off.
--   CHECK email lower case, a real address shape, at most 254 characters. Why: the same address written "Ali@" and "ali@"
--     would be two admins.
--   CHECK disabled_at not before created_at.
--   CHECK a deleted admin is switched off too, deleted not before added (0391). Why: every check that refuses a
--     switched-off admin (fn_admin_login, admin_sign_in, the alert sender's devices) then refuses a deleted one as well.
--   CHECK support@fasolya.com is never switched off or deleted (owner, 2026-12-20, 0391; ADMIN LOGIN RULE point 4). Why: it
--     is Fasolya's own mailbox, the one admin that can always get in. Example: a new admin deletes it by mistake; the next
--     admin to leave the company would leave nobody who can open the app.
--   Deleting an admin keeps its row (deleted_at): admin_action, admin_alert_email and admin_push_subscription point to it.

CREATE TABLE public.admin_user (
  id            bigserial   NOT NULL,
  id_auth_user  uuid        NULL,
  email         text        NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  disabled_at   timestamptz NULL,
  deleted_at    timestamptz NULL,
  CONSTRAINT admin_user_pkey PRIMARY KEY (id),
  CONSTRAINT admin_user_auth_key UNIQUE (id_auth_user),
  CONSTRAINT admin_user_email_key UNIQUE (email),
  CONSTRAINT admin_user_email_check CHECK (email = pg_catalog.lower(email) AND pg_catalog.char_length(email) <= 254
    AND email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  CONSTRAINT admin_user_disabled_check CHECK (disabled_at IS NULL OR disabled_at >= created_at),
  CONSTRAINT admin_user_deleted_check CHECK (deleted_at IS NULL OR (disabled_at IS NOT NULL AND deleted_at >= created_at)) NOT VALID,
  CONSTRAINT admin_user_kept_check CHECK (email <> 'support@fasolya.com' OR (disabled_at IS NULL AND deleted_at IS NULL)) NOT VALID
);
ALTER TABLE public.admin_user ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
