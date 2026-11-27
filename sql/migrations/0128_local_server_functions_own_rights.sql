-- 0128_local_server_functions_own_rights
--
-- RUNS ON: both
-- WHAT:    mark_lines_printed, approve_online_order, erase_customer_delivery_data and fn_sync_checksum run with their own
--          rights (SECURITY DEFINER), like every other function the shop PC's role fasolya_local_server calls. The
--          nightly job is no longer granted to that role: it runs as the database owner on both servers.
-- WHY:     These four ran with the caller's rights, and fasolya_local_server may not read or write any table itself
--          (WRITE-FLOW RULE), so every call from the shop PC was refused (permission denied): tickets printed but never
--          marked printed ("Printer problem", printed again after a restart), app orders could not be approved, deleted
--          customers' phones and addresses were never erased, and the daily checksum never ran. The nightly job commits
--          between steps, so it cannot run with its own rights; the shop PC program already has the owner login it
--          installs and updates the database with. Who may call each function does not change.
-- SAFE:    Changes function settings and one grant; no table changes.
-- MATCHES: sql/rpc/mark_lines_printed.sql, sql/rpc/approve_online_order.sql, sql/rpc/erase_customer_delivery_data.sql,
--          sql/rpc/fn_sync_checksum.sql, sql/rpc/run_daily_jobs.sql

ALTER FUNCTION public.mark_lines_printed(bigint, bigint[]) SECURITY DEFINER;
ALTER FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) SECURITY DEFINER;
ALTER FUNCTION public.erase_customer_delivery_data(bigint, uuid) SECURITY DEFINER;
ALTER FUNCTION public.fn_sync_checksum(text, bigint, text[]) SECURITY DEFINER;
REVOKE EXECUTE ON PROCEDURE public.run_daily_jobs() FROM fasolya_local_server;
