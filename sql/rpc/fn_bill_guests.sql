-- fn_bill_guests(p_id_business bigint, p_name text, p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Reservation history (0309): who joined the business's bills with the app (join_table, cloud only), by
--            nickname only, never a name, phone or email (staff see customers by nickname). Two answers in one read:
--            "named", the bills a guest whose nickname holds p_name joined (the page hands them to list_bill_history as
--            p_bills), and "guests", the nicknames of the bills on the screen (p_ids).
--            Why on the cloud: only the cloud knows who joined; a hybrid shop PC asks through list_bill_guests_server.
--            Example: Riva's cashier types "lana"; the cloud answers the 3 bills Lana joined, and the history lists them.
-- INPUTS:    the business (from the caller's login); part of a nickname, any letters' case, or NULL; the bills shown, or NULL
-- OUTPUT:    {"named": [bill ids, newest first, at most 5,000], "guests": [{id_reservation, nicknames: [in the order they
--            joined; null for a deleted account]}]}
-- TABLES:    join_table, customer (read)
-- LOCKS:     none (a read)
-- CHECKS:    none: its callers check the login and the inputs
-- CALLED BY: list_bill_guests, list_bill_guests_server
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_bill_guests(p_id_business bigint, p_name text, p_ids bigint[])
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.jsonb_build_object(
    'named', CASE WHEN p_name IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT pg_catalog.jsonb_agg(id_reservation ORDER BY id_reservation DESC) FROM (
        SELECT DISTINCT j.id_reservation FROM public.join_table j JOIN public.customer c ON c.id = j.id_customer
         WHERE j.id_business = p_id_business AND pg_catalog.strpos(pg_catalog.lower(c.nickname), pg_catalog.lower(pg_catalog.btrim(p_name))) > 0
         ORDER BY j.id_reservation DESC LIMIT 5000) x), '[]'::jsonb) END,
    'guests', COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', id_reservation, 'nicknames', nicknames) ORDER BY id_reservation)
        FROM (SELECT j.id_reservation, pg_catalog.jsonb_agg(c.nickname ORDER BY j.id) AS nicknames
                FROM public.join_table j LEFT JOIN public.customer c ON c.id = j.id_customer
               WHERE j.id_business = p_id_business AND j.id_reservation = ANY (COALESCE(p_ids, '{}'))
               GROUP BY j.id_reservation) g), '[]'::jsonb))
$$;
ALTER FUNCTION public.fn_bill_guests(bigint, text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_guests(bigint, text, bigint[]) FROM PUBLIC;
