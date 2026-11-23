-- 0060_function_owners_read_the_login
--
-- RUNS ON: cloud
-- WHAT:    fasolya_api and fasolya_sync_apply (the roles that own the functions) become members of Supabase's authenticated
--          role, so inside every function they may use the auth schema and call auth.jwt() and auth.uid().
-- WHY:     On Supabase, auth.jwt() already exists, so migration 0001 skipped the block that grants USAGE on schema auth, and
--          Supabase does not let the migration login grant it directly (only supabase_admin may). Every function that reads
--          the login (fn_staff_login, fn_customer_login, fn_server_login, apply_sync_batch) failed with "permission denied
--          for schema auth", so on a cloud built from the migrations nobody could do anything. Example: Riva signs up and
--          opens table 5; open_bill is refused every time. Found when the attack suite first ran on the dev project.
--          authenticated holds USAGE on auth (and EXECUTE on its functions); the two roles gain nothing else from it: they
--          already read every table and own the functions. The sync-push skip checks the exact role name (current_user =
--          fasolya_sync_apply), which membership does not change. The migration login may grant authenticated (it holds it
--          with admin option on Supabase). The local server needs none of this: 0001 creates auth.jwt() there and grants it.
-- MATCHES: sql/RULES.md RPC ONLY RULE point 4

GRANT authenticated TO fasolya_api, fasolya_sync_apply;
