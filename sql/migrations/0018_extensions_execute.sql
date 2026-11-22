-- 0018_extensions_execute
--
-- RUNS ON: both
-- WHAT:    The function owner may use the functions of the "extensions" schema (pgcrypto's crypt and
--          gen_salt, for staff password hashes).
-- WHY:     Migration 0001 takes EXECUTE away from PUBLIC on every new function by default, which also
--          covered pgcrypto's functions when the extension was created, so add_staff could not hash a
--          password. Logins still get nothing here. Found by sql_test/30_settings.sql.
-- MATCHES: sql/rpc/add_staff.sql, sql/rpc/update_staff.sql

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA extensions TO fasolya_api;
