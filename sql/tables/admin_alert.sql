-- admin_alert:
-- -id
-- -kind
-- -id_business
-- -ref
-- -times
-- -first_at
-- -last_at
-- -email_sent_at
-- -push_sent_at
-- -seen_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Each problem the admin must hear about, once: a critical error, a silent shop PC, a stuck sync, a missed
--                nightly check, a push never sent, a missing backup. The alert job (to come) adds or counts rows; the
--                sender emails every address of admin_alert_email and pushes to every device of admin_push_subscription;
--                the admin app shows them on its bell.
--                Why a row per problem: the job looks every few minutes, and without it the same dead shop PC would be
--                emailed every few minutes. The same problem again within the hour only counts up (times, last_at).
--                Example: a bug fails 500 times in a minute at Riva; one row says INVALID_VALUE at Riva, 500 times, and
--                one email goes.
-- USED BY:       the alert job and the sender (to come); the admin app's bell. Until they are built, no function writes it.
-- RELATIONSHIPS: business.id → admin_alert.id_business (one-to-many; NULL for a problem of no business: a missing backup)
-- FIELDS:
--   id             (bigint) row number
--   kind           (varchar(40)) critical_error | shop_pc_silent | sync_stuck | nightly_job_missed | push_not_sent |
--                  backup_missing
--   id_business    (bigint, NULL only for backup_missing) the business it is about
--   ref            (varchar(100), NULL when the kind needs none) what it is about: the error code of a critical_error
--   times          (integer) how many times it happened since first_at
--   first_at       (timestamptz) when it was first found
--   last_at        (timestamptz) when it was last found
--   email_sent_at  (timestamptz, NULL until the email went) the email to every address on the list
--   push_sent_at   (timestamptz, NULL until the push went) the push to every admin device
--   seen_at        (timestamptz, NULL until an admin opened it on the bell)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/admin_list_alerts.sql (read), rpc/admin_mark_alerts_seen.sql (update seen_at) (0384); the alert job and the
--                sender (0385)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): cloud only, no login has any right on it.
--   CHECK the kinds above. Why: a sender that meets an unknown kind has no words for it.
--   CHECK id_business NULL exactly for backup_missing; ref set exactly for critical_error. Why: "a critical error at no
--     business, code unknown" tells the admin nothing to act on.
--   CHECK times >= 1 and last_at not before first_at; email_sent_at and push_sent_at not before first_at.
--   Email and push are tracked apart. Why: when the email fails, the push still goes, and the email is tried again alone.
--   Never deleted for now: a cleanup of old alerts comes with the job, written into the SOFT-DELETE RULE then.

CREATE TABLE public.admin_alert (
  id             bigserial    NOT NULL,
  kind           varchar(40)  NOT NULL,
  id_business    bigint       NULL,
  ref            varchar(100) NULL,
  times          integer      NOT NULL DEFAULT 1,
  first_at       timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  last_at        timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  email_sent_at  timestamptz  NULL,
  push_sent_at   timestamptz  NULL,
  seen_at        timestamptz  NULL,
  CONSTRAINT admin_alert_pkey PRIMARY KEY (id),
  CONSTRAINT admin_alert_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT admin_alert_kind_check CHECK (kind IN ('critical_error', 'shop_pc_silent', 'sync_stuck', 'nightly_job_missed',
    'push_not_sent', 'backup_missing')),
  CONSTRAINT admin_alert_business_check CHECK ((id_business IS NULL) = (kind = 'backup_missing')),
  CONSTRAINT admin_alert_ref_check CHECK ((ref IS NOT NULL) = (kind = 'critical_error')
    AND (ref IS NULL OR ref ~ '^[A-Za-z0-9_.:-]{1,100}$')),
  CONSTRAINT admin_alert_times_check CHECK (times >= 1 AND last_at >= first_at
    AND (email_sent_at IS NULL OR email_sent_at >= first_at) AND (push_sent_at IS NULL OR push_sent_at >= first_at))
);
ALTER TABLE public.admin_alert ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
