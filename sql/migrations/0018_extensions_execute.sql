-- 0018_extensions_execute
--
-- RUNS ON: both
-- WHAT:    The function owner may use pgcrypto's functions in the "extensions" schema (crypt and gen_salt,
--          for staff password hashes).
-- WHY:     Migration 0001 takes EXECUTE away from PUBLIC on every new function by default, which also
--          covered pgcrypto's functions when the extension was created, so add_staff could not hash a
--          password. Logins still get nothing here. Found by sql_test/30_settings.sql.
-- MATCHES: sql/rpc/add_staff.sql, sql/rpc/update_staff.sql

-- Only pgcrypto's own functions (owner's exception, 2026-12-20: edited after it ran): the first version granted every
-- function in "extensions", and a new Supabase project keeps functions of its own there (apply_pg_net_grants) that the
-- migration role may not grant, so the first release on the production project failed here. Databases that ran the first
-- version keep its grants; pgcrypto's functions are granted on all of them, which is all add_staff and update_staff need.
DO $$
DECLARE f regprocedure;
BEGIN
  FOR f IN SELECT p.oid::regprocedure FROM pg_catalog.pg_proc p
           JOIN pg_catalog.pg_depend d ON d.classid = 'pg_catalog.pg_proc'::regclass AND d.objid = p.oid AND d.deptype = 'e'
           JOIN pg_catalog.pg_extension e ON e.oid = d.refobjid AND e.extname = 'pgcrypto'
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO fasolya_api', f);
  END LOOP;
END $$;
