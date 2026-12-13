-- list_bill_guests(p_name text, p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Reservation history (0309): who joined the business's bills with the app, by nickname (fn_bill_guests): the
--            bills a nickname joined, for the name filter, and the guests of the bills on the screen. A hybrid shop PC
--            answers its tablets through list_bill_guests_server; with no internet the page shows the bills without them.
-- INPUTS:    part of a nickname (1 to 60 letters) or NULL; the bills shown (at most 50) or NULL
-- OUTPUT:    see fn_bill_guests
-- TABLES:    through fn_bill_guests (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    permission 'view_reports' (the page's; the owner always); a name of 1 to 60 letters, at most 50 bills
--            (INVALID_VALUE)
-- CALLED BY: the staff app's Reservation history page, on the cloud
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Writes nothing (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_bill_guests(p_name text, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('view_reports');
  IF (p_name IS NOT NULL AND pg_catalog.char_length(pg_catalog.btrim(p_name)) NOT BETWEEN 1 AND 60) OR COALESCE(pg_catalog.cardinality(p_ids), 0) > 50 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name of 1 to 60 letters, at most 50 bills', NULL, NULL);
  END IF;
  RETURN public.fn_bill_guests(l.o_id_business, p_name, p_ids);
END
$$;
ALTER FUNCTION public.list_bill_guests(text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_guests(text, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_guests(text, bigint[]) TO authenticated;
