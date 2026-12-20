-- 0378_admin_tables
--
-- RUNS ON: cloud
-- WHAT:    The admin app's six tables, cloud only, each named admin_ (ADMIN TABLE RULE): admin_user (who may open it),
--          admin_action (what each admin did, append-only: trg_admin_action_immutable), admin_backup_run (each night's
--          backup copy that worked), admin_alert (each problem to tell the admins, once), admin_alert_email (the addresses
--          that get the alert emails, as many as wanted) and admin_push_subscription (the admins' devices for push).
--          RLS on, no policy and no grant on any of them: only admin functions will read or write them. The function
--          owner may delete only admin_push_subscription rows (SOFT-DELETE RULE); the sync account has no right on them.
-- WHY:     Owner, 2026-12-20: an admin app to watch every business, its subscription, its shop PC and the system's errors,
--          with alerts by email and push, and a record of every manual change. Example: Riva pays 15 USD in cash; the admin
--          adds her month, and admin_action keeps who did it and why.
-- SAFE:    Only new tables; nothing existing reads or writes them. The functions that use them come with the admin app.
-- MATCHES: sql/tables/admin_user.sql, sql/tables/admin_action.sql, sql/tables/admin_backup_run.sql, sql/tables/admin_alert.sql,
--          sql/tables/admin_alert_email.sql, sql/tables/admin_push_subscription.sql, sql/triggers/fn_raise_immutable.sql
-- TESTS:   sql_test/attack/117_admin_tables.sql

-- tables/admin_user.sql
CREATE TABLE public.admin_user (
  id            bigserial   NOT NULL,
  id_auth_user  uuid        NOT NULL,
  email         text        NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  disabled_at   timestamptz NULL,
  CONSTRAINT admin_user_pkey PRIMARY KEY (id),
  CONSTRAINT admin_user_auth_key UNIQUE (id_auth_user),
  CONSTRAINT admin_user_email_key UNIQUE (email),
  CONSTRAINT admin_user_email_check CHECK (email = pg_catalog.lower(email) AND pg_catalog.char_length(email) <= 254
    AND email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  CONSTRAINT admin_user_disabled_check CHECK (disabled_at IS NULL OR disabled_at >= created_at)
);
ALTER TABLE public.admin_user ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)

-- tables/admin_action.sql
CREATE TABLE public.admin_action (
  id             bigserial   NOT NULL,
  id_admin_user  bigint      NOT NULL,
  id_business    bigint      NULL,
  action         varchar(40) NOT NULL,
  reason         text        NOT NULL,
  details        jsonb       NOT NULL DEFAULT '{}'::jsonb,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT admin_action_pkey PRIMARY KEY (id),
  CONSTRAINT admin_action_admin_fkey FOREIGN KEY (id_admin_user) REFERENCES public.admin_user (id) ON DELETE RESTRICT,
  CONSTRAINT admin_action_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT admin_action_action_check CHECK (action IN ('add_month', 'reverse_month', 'add_admin', 'disable_admin',
    'add_alert_email', 'remove_alert_email')),
  CONSTRAINT admin_action_business_check CHECK ((id_business IS NOT NULL) = (action IN ('add_month', 'reverse_month'))),
  CONSTRAINT admin_action_reason_check CHECK (pg_catalog.char_length(pg_catalog.btrim(reason)) BETWEEN 3 AND 500),
  CONSTRAINT admin_action_details_check CHECK (pg_catalog.jsonb_typeof(details) = 'object'
    AND pg_catalog.char_length(details::text) <= 4000)
);
ALTER TABLE public.admin_action ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
CREATE TRIGGER trg_admin_action_immutable BEFORE UPDATE OR DELETE ON public.admin_action
  FOR EACH ROW EXECUTE FUNCTION public.fn_raise_immutable();

-- tables/admin_backup_run.sql
CREATE TABLE public.admin_backup_run (
  id           bigserial   NOT NULL,
  name         varchar(40) NOT NULL,
  file_name    text        NOT NULL,
  size_bytes   bigint      NOT NULL,
  finished_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT admin_backup_run_pkey PRIMARY KEY (id),
  CONSTRAINT admin_backup_run_file_key UNIQUE (name, file_name),
  CONSTRAINT admin_backup_run_name_check CHECK (name ~ '^[a-z0-9-]{1,40}$'),
  CONSTRAINT admin_backup_run_file_check CHECK (pg_catalog.char_length(file_name) BETWEEN 1 AND 200 AND file_name !~ '[[:cntrl:]]'),
  CONSTRAINT admin_backup_run_size_check CHECK (size_bytes > 1024)
);
ALTER TABLE public.admin_backup_run ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)

-- tables/admin_alert.sql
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

-- tables/admin_alert_email.sql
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

-- tables/admin_push_subscription.sql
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

-- the sync account gets SELECT, INSERT and UPDATE on every new table by default (0001); it never applies an admin row
REVOKE ALL ON public.admin_user, public.admin_action, public.admin_backup_run, public.admin_alert, public.admin_alert_email,
  public.admin_push_subscription FROM fasolya_sync_apply;
GRANT DELETE ON public.admin_push_subscription TO fasolya_api;   -- push turned off, or the address gone (SOFT-DELETE RULE list)
