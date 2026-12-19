-- 0373_sync_runs_name_checks
--
-- RUNS ON: both
-- WHAT:    Lets the sync account (fasolya_sync_apply) run fn_name_valid and fn_description_ok, the functions the table
--          rules menu_name_valid_check, product_name_valid_check and product_description_check call.
-- WHY:     A CHECK runs its function with the rights of whoever saves the row. On the cloud a hybrid shop PC's rows are
--          saved by apply_sync_batch as fasolya_sync_apply, which could not run these two (0146, 0193, 0239 granted them to
--          nobody). So every pushed menu or product row failed (permission denied, SYNC_ROW_FAILED), and the shop PC's
--          queue stopped behind it. Example: Riva renames "Cola" on her shop PC; the cloud refuses that row, and nothing
--          she sells after it reaches the cloud.
-- SAFE:    Both functions only read the value given to them (IMMUTABLE, no table read), so running them opens nothing.
--          The role exists on both servers (0001); on the shop PC nothing saves as it, so there it changes nothing.
-- MATCHES: sql/rpc/fn_name_valid.sql, sql/rpc/fn_description_ok.sql
-- TESTS:   sql_test/attack/18_sync_push.sql (Q14: a pushed section and product are saved; the guard: every function a
--          table rule, default or index calls can be run by the sync account)

GRANT EXECUTE ON FUNCTION public.fn_name_valid(jsonb) TO fasolya_sync_apply;
GRANT EXECUTE ON FUNCTION public.fn_description_ok(jsonb) TO fasolya_sync_apply;
