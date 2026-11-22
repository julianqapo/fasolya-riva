-- 0001_roles_privileges_auth
--
-- RUNS ON: both
-- WHAT:    Creates the database roles, takes every default right away from logins, creates the
--          migration tracking table (schema_migration), the extensions schema with pgcrypto,
--          and, on the local server only, the auth.uid() / auth.jwt() functions with the same
--          names Supabase has.
-- WHY:     RPC ONLY RULE (design notes): no login ever writes a table, and EXECUTE is given
--          only on the functions the apps call. Supabase gives every new table and function to
--          anon and authenticated by default, so this migration takes that away first, before
--          any table exists. The auth functions let the same RLS policies and functions run
--          unchanged on the local server (CLAUDE.md section 2, "JWT claims shim").
-- MATCHES: sql/tables/schema_migration.sql
--
-- Per-server setting, set by the installer / cloud setup, never by a migration (a migration
-- that runs on both cannot know which server it is on):
--   ALTER DATABASE <db> SET app.origin = 'local';   -- or 'cloud'
--   ALTER DATABASE <db> SET timezone = 'UTC';       -- TIME RULE

-- 1. Roles. On Supabase anon and authenticated already exist; the local server creates
--    authenticated only (design notes, RPC ONLY RULE point 1).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
  -- Owns every function that logins may call, and every internal function. Bypasses RLS
  -- because RLS would otherwise hide the rows the function must check. Owns no table.
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'fasolya_api') THEN
    CREATE ROLE fasolya_api NOLOGIN BYPASSRLS;
  END IF;
  -- Owns apply_sync_batch and nothing else (RPC ONLY RULE point 5): the app.sync_push fallback
  -- skips triggers only for this owner, so no other function may share it.
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'fasolya_sync_apply') THEN
    CREATE ROLE fasolya_sync_apply NOLOGIN BYPASSRLS;
  END IF;
END $$;
-- The migration login must be a member of the two owner roles, or "ALTER FUNCTION ... OWNER TO
-- fasolya_api" in later migrations fails. Why: on hosted Supabase the migration login (postgres) is not
-- a superuser, and since Postgres 16 creating a role does not make its creator a member. Example: the
-- dev project stopped at 0007 with "must be able to SET ROLE fasolya_api" (2026-11-22). Logins
-- (authenticated, anon) get nothing from this.
GRANT fasolya_api, fasolya_sync_apply TO CURRENT_USER;

-- 2. The public schema: logins may use it (to read tables RLS allows, and call granted
--    functions) but never create anything in it.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO authenticated, fasolya_api, fasolya_sync_apply;
-- The two owner roles need CREATE on public, or "ALTER FUNCTION ... OWNER TO fasolya_api" is refused
-- (Postgres requires it of the new owner unless the migration login is a superuser, which it is not on
-- hosted Supabase). Logins still get no CREATE, and no login can act as these roles.
GRANT CREATE ON SCHEMA public TO fasolya_api, fasolya_sync_apply;
DO $$
BEGIN
  -- anon gets nothing (owner's decision 2026-11-21: everyone logs in first).
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON SCHEMA public FROM anon';
    EXECUTE 'REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon';
    EXECUTE 'REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon';
    EXECUTE 'REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon';
    EXECUTE 'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM anon';
    EXECUTE 'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon';
    EXECUTE 'ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon';
  END IF;
END $$;

-- 3. Default rights for every table, sequence and function the migration role creates from
--    now on (RPC ONLY RULE point 1 and 2).
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES    FROM PUBLIC, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM PUBLIC, authenticated;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM authenticated;
-- The function owner may read, add and change rows of every table; DELETE is granted table by
-- table, only on the SOFT-DELETE RULE's "may be hard-deleted" list.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE ON TABLES TO fasolya_api, fasolya_sync_apply;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO fasolya_api, fasolya_sync_apply;

-- 4. Extensions: pgcrypto (bcrypt for password_hash) in the schema "extensions", where
--    Supabase keeps it, so functions call extensions.crypt() the same way on both servers.
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
GRANT USAGE ON SCHEMA extensions TO fasolya_api;

-- 5. auth.uid() and auth.jwt() on the local server. Supabase defines them already; here they
--    read the claims the local server sets on every request (SET LOCAL request.jwt.claims),
--    with exactly Supabase's names (CLAUDE.md, Known risks).
DO $$
BEGIN
  IF pg_catalog.to_regprocedure('auth.uid()') IS NULL THEN
    EXECUTE 'CREATE SCHEMA IF NOT EXISTS auth';
    EXECUTE $f$
      CREATE FUNCTION auth.jwt() RETURNS jsonb
        LANGUAGE sql STABLE SET search_path = '' AS
      $b$ SELECT COALESCE(NULLIF(pg_catalog.current_setting('request.jwt.claims', true), ''), '{}')::jsonb $b$
    $f$;
    EXECUTE $f$
      CREATE FUNCTION auth.uid() RETURNS uuid
        LANGUAGE sql STABLE SET search_path = '' AS
      $b$ SELECT NULLIF(auth.jwt() ->> 'sub', '')::uuid $b$
    $f$;
    EXECUTE 'GRANT USAGE ON SCHEMA auth TO authenticated, fasolya_api, fasolya_sync_apply';
    EXECUTE 'GRANT EXECUTE ON FUNCTION auth.jwt(), auth.uid() TO authenticated, fasolya_api, fasolya_sync_apply';
  END IF;
END $$;

-- 6. The migration tracking table (sql/tables/schema_migration.sql). First, because the
--    migration runner records this migration in it.
CREATE TABLE public.schema_migration (
  version    integer     NOT NULL,
  name       varchar(100) NOT NULL,
  runs_on    varchar(5)  NOT NULL,
  status     varchar(20) NOT NULL,
  applied_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT schema_migration_pkey PRIMARY KEY (version),
  CONSTRAINT schema_migration_runs_on_check CHECK (runs_on IN ('both', 'cloud', 'local')),
  CONSTRAINT schema_migration_status_check CHECK (status IN ('applied', 'not_for_this_server'))
);
ALTER TABLE public.schema_migration ENABLE ROW LEVEL SECURITY;   -- no policy: no login reads it
