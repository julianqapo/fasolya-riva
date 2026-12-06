-- list_bill_requests() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   A customer's "Ask for the bill" in hybrid (ask_for_bill): the phone talks only to the cloud, the waiter's tablet
--            only to the shop PC. The business's active shop PC asks for the requests it has not taken yet: each seated
--            customer's last request (join_table.bill_requested_at), newer than the last one it took (bill_request_sent_at),
--            at a table still open. It marks the bill on its own database (apply_bill_request), then tells the cloud
--            (mark_bill_requests_sent).
--            Why on the seat and not on the bill: the cloud copy of the bill is the shop's, and the next sync from the shop
--            puts its own value back (owner's decision, 2026-11-27); a request kept only there would be lost.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    [{"id": the seat, "id_reservation": the bill, "requested_at"}], oldest first, at most 200
-- TABLES:    join_table (read), business_sync (read, through fn_server_login)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the shop PC program (shop-pc/server/src/cloud/bill-requests.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.list_bill_requests()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v jsonb;
BEGIN
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', x.id, 'id_reservation', x.id_reservation,
           'requested_at', x.bill_requested_at) ORDER BY x.bill_requested_at, x.id), '[]'::jsonb) INTO v
    FROM (SELECT j.id, j.id_reservation, j.bill_requested_at FROM public.join_table j
           WHERE j.id_business = v_biz AND NOT j.is_discharged AND j.bill_requested_at IS NOT NULL
             AND (j.bill_request_sent_at IS NULL OR j.bill_request_sent_at < j.bill_requested_at)
           ORDER BY j.bill_requested_at, j.id LIMIT 200) x;
  RETURN v;
END
$$;
ALTER FUNCTION public.list_bill_requests() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_requests() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_requests() TO authenticated;
