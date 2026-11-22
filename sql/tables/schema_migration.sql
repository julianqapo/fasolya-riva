-- schema_migration:
-- -version
-- -name
-- -runs_on
-- -status
-- -applied_at
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The list of migrations this server has handled. The migration runner runs only
--                the migrations not in it yet, in number order, each in its own transaction, and
--                records each one: 'applied' if it ran here, 'not_for_this_server' if its RUNS ON
--                is the other server (CLAUDE.md section 4).
--                Why: a database must never run a migration twice (a CREATE TABLE that runs again
--                fails) and must never skip one (a missing column breaks every function that
--                uses it).
-- USED BY:       the migration runner only (installer, app update on the local server, cloud
--                deploy). No page, no login.
-- RELATIONSHIPS: none (no id_business: it is the server's own list, BUSINESS ISOLATION RULE,
--                NO ID_BUSINESS line).
-- FIELDS:
--   version     (integer) the NNNN number of the migration file, e.g. 7 for 0007_....sql
--   name        (varchar(100)) the rest of the file name, e.g. 'add_note_to_booking'
--   runs_on     (varchar(5)) 'both' | 'cloud' | 'local', copied from the file's RUNS ON line
--   status      (varchar(20)) 'applied' = it ran on this server; 'not_for_this_server' = it
--               belongs to the other server and was only recorded, so it is never tried again
--   applied_at  (timestamptz) when it ran or was recorded
-- TRIGGERS:      none
-- FUNCTIONS:     none (written by the migration runner with its own database role)
-- RULES:
--   PRIMARY KEY (version): a migration can be recorded only once. Why: two runners started at
--     the same time (an app update while the installer still runs) would otherwise both run
--     0007; the second insert fails and its transaction, the migration included, is undone.
--   CHECK runs_on / status: only the known values. Why: a typo like 'clould' would make the
--     runner treat the migration as unknown on both servers.
--   Created by migration 0001 itself, before anything else, because the runner records 0001 in it.
--   RLS on, no policy: no login can read it. Why: it shows the exact schema version of a server,
--     which only the developer needs.

CREATE TABLE public.schema_migration (
  version    integer      NOT NULL,
  name       varchar(100) NOT NULL,
  runs_on    varchar(5)   NOT NULL,
  status     varchar(20)  NOT NULL,
  applied_at timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT schema_migration_pkey PRIMARY KEY (version),
  CONSTRAINT schema_migration_runs_on_check CHECK (runs_on IN ('both', 'cloud', 'local')),
  CONSTRAINT schema_migration_status_check CHECK (status IN ('applied', 'not_for_this_server'))
);
