-- list_late_online_payments() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10 (0303): the Corrections page's "Paid online, not on a bill" and the count
--            beside Corrections in the menu: the business's online payments that are on no bill (fn_late_online_payments),
--            for staff to give back. A hybrid shop PC answers its tablets through list_late_online_payments_server.
-- INPUTS:    none
-- OUTPUT:    see fn_late_online_payments
-- TABLES:    through fn_late_online_payments (read)
-- LOCKS:     none (a read)
-- CHECKS:    permission 'corrections' (the page's, as Money back)
-- CALLED BY: the staff app's Corrections page and its menu count, on the cloud
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE

CREATE FUNCTION public.list_late_online_payments()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  RETURN public.fn_late_online_payments(l.o_id_business);
END
$$;
ALTER FUNCTION public.list_late_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_late_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_late_online_payments() TO authenticated;
