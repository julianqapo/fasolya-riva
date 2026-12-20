-- admin_alert_email:
-- -id
-- -email
-- -id_admin_user_added
-- -added_at
-- -removed_at
-- -id_admin_user_removed
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The addresses that get an email for every admin_alert, as many as the admins want (owner, 2026-12-20).
--                An address does not have to be an admin: a developer can get the emails without opening the admin app.
--                Why a list and not the admins' own emails: the person who must fix a bug is not always an admin.
-- USED BY:       the admin app's settings: admin_add_alert_email, admin_remove_alert_email, admin_list_alert_emails
--                (0379); the alert sender reads the addresses not removed (admin_alert_batch, 0385).
-- RELATIONSHIPS: admin_user.id → admin_alert_email.id_admin_user_added (one-to-many)
--                admin_user.id → admin_alert_email.id_admin_user_removed (one-to-many)
-- FIELDS:
--   id                     (bigint) row number
--   email                  (text) the address, lower case
--   id_admin_user_added    (bigint) the admin who added it
--   added_at               (timestamptz)
--   removed_at             (timestamptz, NULL while it gets the emails) when it was removed
--   id_admin_user_removed  (bigint, set with removed_at) the admin who removed it
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/admin_add_alert_email.sql (insert), rpc/admin_remove_alert_email.sql (update), rpc/admin_list_alert_emails.sql
--                (reads); rpc/admin_alert_batch.sql (reads, 0385)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): cloud only, no login has any right on it.
--   No id_business: the list is Fasolya's (NO ID_BUSINESS list).
--   CHECK email lower case, a real address shape, at most 254 characters.
--   UNIQUE email among the addresses not removed (partial index). Why: one address twice gets every alert twice. A removed
--     address may be added again: a new row.
--   CHECK removed_at and id_admin_user_removed set together, removed_at not before added_at.
--   Never deleted: a removed address keeps its row, so who got the alerts, and until when, stays known (SOFT-DELETE RULE).

CREATE TABLE public.admin_alert_email (
  id                     bigserial   NOT NULL,
  email                  text        NOT NULL,
  id_admin_user_added    bigint      NOT NULL,
  added_at               timestamptz NOT NULL DEFAULT pg_catalog.now(),
  removed_at             timestamptz NULL,
  id_admin_user_removed  bigint      NULL,
  CONSTRAINT admin_alert_email_pkey PRIMARY KEY (id),
  CONSTRAINT admin_alert_email_added_fkey FOREIGN KEY (id_admin_user_added) REFERENCES public.admin_user (id) ON DELETE RESTRICT,
  CONSTRAINT admin_alert_email_removed_fkey FOREIGN KEY (id_admin_user_removed) REFERENCES public.admin_user (id) ON DELETE RESTRICT,
  CONSTRAINT admin_alert_email_email_check CHECK (email = pg_catalog.lower(email) AND pg_catalog.char_length(email) <= 254
    AND email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  CONSTRAINT admin_alert_email_removed_check CHECK ((removed_at IS NULL) = (id_admin_user_removed IS NULL)
    AND (removed_at IS NULL OR removed_at >= added_at))
);
ALTER TABLE public.admin_alert_email ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
CREATE UNIQUE INDEX admin_alert_email_active_key ON public.admin_alert_email (email) WHERE removed_at IS NULL;
