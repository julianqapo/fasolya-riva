-- mark_bill_requests_sent(p_items jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The shop PC took these "Ask for the bill" requests (list_bill_requests) and marked the bills on its own
--            database: each seat's request is marked sent, only if it is still the same request (compare-and-set on its
--            time), so a customer who asked again a moment later is not swallowed and is taken on the next look.
-- INPUTS:    p_items  [{"id": the seat, "requested_at": the time list_bill_requests gave}], at most 200
-- OUTPUT:    {"marked": how many}
-- TABLES:    join_table (update bill_request_sent_at)
-- LOCKS:     the business lock (fn_server_login); each seat by its one compare-and-set UPDATE
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a list of {id, requested_at}, at most 200
--            (INVALID_VALUE); only this business's seats
-- CALLED BY: the shop PC program (shop-pc/server/src/cloud/bill-requests.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row: the
--            shop PC's own note of what it took (P10 list).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, INVALID_VALUE

CREATE FUNCTION public.mark_bill_requests_sent(p_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) > 200
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
                 WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(pg_catalog.jsonb_typeof(e -> 'id'), '') <> 'number'
                    OR COALESCE(pg_catalog.jsonb_typeof(e -> 'requested_at'), '') <> 'string'
                    OR (e ->> 'id') !~ '^[0-9]{1,18}$' OR (e ->> 'requested_at') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9:.+-]+(Z)?$') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a list of {id, requested_at}, at most 200', 'join_table', NULL);
  END IF;
  UPDATE public.join_table j SET bill_request_sent_at = j.bill_requested_at
    FROM pg_catalog.jsonb_array_elements(p_items) e
   WHERE j.id_business = v_biz AND j.id = (e ->> 'id')::bigint AND j.bill_requested_at = (e ->> 'requested_at')::timestamptz;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_bill_requests_sent(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_bill_requests_sent(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_bill_requests_sent(jsonb) TO authenticated;
