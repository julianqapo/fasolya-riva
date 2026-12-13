-- list_bill_guests_server(p_name text, p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Reservation history, hybrid (0309): list_bill_guests for a tablet on a hybrid shop PC, whose login the cloud
--            does not know. The shop PC checks the tablet's login and its view_reports on its own database first
--            (shop-pc/server/src/cloud/history.ts), then asks here with its own login.
-- INPUTS:    part of a nickname (1 to 60 letters) or NULL; the bills shown (at most 50) or NULL
-- OUTPUT:    see fn_bill_guests
-- TABLES:    through fn_bill_guests (read)
-- LOCKS:     none (a read)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a hybrid business (SYNC_NOT_HYBRID); a
--            name of 1 to 60 letters, at most 50 bills (INVALID_VALUE)
-- CALLED BY: the shop PC program, for a tablet's list_bill_guests
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, SYNC_NOT_HYBRID, INVALID_VALUE

CREATE FUNCTION public.list_bill_guests_server(p_name text, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  IF (p_name IS NOT NULL AND pg_catalog.char_length(pg_catalog.btrim(p_name)) NOT BETWEEN 1 AND 60) OR COALESCE(pg_catalog.cardinality(p_ids), 0) > 50 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name of 1 to 60 letters, at most 50 bills', NULL, NULL);
  END IF;
  RETURN public.fn_bill_guests(v_biz, p_name, p_ids);
END
$$;
ALTER FUNCTION public.list_bill_guests_server(text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_guests_server(text, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_guests_server(text, bigint[]) TO authenticated;
