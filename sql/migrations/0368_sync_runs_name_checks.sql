-- 0368_sync_runs_name_checks
--
-- RUNS ON: both
-- WHAT:    The role that saves a shop PC's rows on the cloud (fasolya_sync_apply, the owner of apply_sync_batch) may run the
--          two functions the CHECKs of menu and product call: fn_name_valid and fn_description_ok.
-- WHY:     PostgreSQL runs a CHECK's function as whoever saves the row. Only fasolya_api could run these two, so the cloud
--          refused every product and menu row a shop PC sent ("permission denied for function fn_description_ok"), and a
--          refused row is tried again forever with every later row waiting behind it. product.item_left changes with every
--          stock sale, so a hybrid shop's sync stopped at its first one. Since 0146 (product) and 0239 (menu). Example: Riva's
--          shop PC sells a cola; nothing she does after it reaches the cloud, and her only backup stops there.
-- SAFE:    Both functions only look at the text they are given (IMMUTABLE, no table read); no login gets them.
-- MATCHES: sql/rpc/fn_name_valid.sql, sql/rpc/fn_description_ok.sql
-- TESTS:   sql_test/attack/18_sync_push.sql Q13 (and Q14, every later CHECK function), sql_test/unit_conversion.sh UC11

GRANT EXECUTE ON FUNCTION public.fn_name_valid(jsonb) TO fasolya_sync_apply;
GRANT EXECUTE ON FUNCTION public.fn_description_ok(jsonb) TO fasolya_sync_apply;
