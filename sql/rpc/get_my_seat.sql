-- get_my_seat() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Where the customer sits right now: the open table they joined (scanned its QR code), at any business. The
--            customer app's "You're at Riva · Table 5" card on Places and the place's page, and the table page's title.
--            A customer sits at one table at a time (joining another bill ends the old join: LEAVING RULE).
-- INPUTS:    none
-- OUTPUT:    {id_business, slug, name, type, place, since} or NULL when they sit nowhere
--            place: the table's name ("5", "A12"); since: when they sat down
-- TABLES:    join_table, reservation, place, business, business_type (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (fn_customer_login)
-- CALLED BY: customer app (Places, a place's page, the table page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE

CREATE FUNCTION public.get_my_seat()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id_business', b.id, 'slug', b.organization_slug, 'name', b.name, 'type', bt.name,
            'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = r.id_business AND pl.id = r.id_place),
            'since', j.created_at)
     FROM public.join_table j
     JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
     JOIN public.business b ON b.id = j.id_business
     JOIN public.business_type bt ON bt.id = b.id_business_type
    WHERE j.id_customer = v_me AND NOT j.is_discharged
    ORDER BY j.created_at DESC LIMIT 1);
END
$$;
ALTER FUNCTION public.get_my_seat() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_seat() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_seat() TO authenticated;
