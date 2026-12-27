-- list_overpaid_bills() RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Lists every reservation in this business that has an unreturned overpayment balance on reservation_transaction
--            (SUM(amount_in_base_currency) WHERE type = 'overpayment' > 0, 0424), newest first: e.g. a customer paid online
--            after their bill closed (or after their debt was already paid). Works on both cloud and shop PC (even offline),
--            so Corrections and its sidebar badge always see unreturned overpayments from the reservation ledger itself.
-- INPUTS:    none
-- OUTPUT:    [{"id_reservation", "overpaid", "id_currency", "order_type", "place_number", "paid_at", "note"}], [] when none
--            overpaid is in the business's base currency (id_currency is the base currency).
-- TABLES:    reservation_transaction, reservation, place, currency (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with 'corrections' permission (fn_staff_login: NO_PERMISSION)
-- CALLED BY: staff app: Corrections and sidebar badge (shared/services/supabase/corrections.ts)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN

CREATE FUNCTION public.list_overpaid_bills()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_base bigint; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
           'id_reservation', x.id_reservation, 'overpaid', x.overpaid, 'id_currency', v_base,
           'order_type', r.order_type, 'place_number', pl.number, 'paid_at', x.paid_at, 'note', x.note)
           ORDER BY x.paid_at DESC, x.id_reservation DESC), '[]'::jsonb)
    INTO v_out
    FROM (
      SELECT t.id_reservation,
             SUM(t.amount_in_base_currency) AS overpaid,
             MAX(t.created_at) FILTER (WHERE t.amount > 0 AND t.id_reversed_transaction IS NULL) AS paid_at,
             (ARRAY_AGG(t.note ORDER BY t.id DESC) FILTER (WHERE t.amount > 0 AND t.id_reversed_transaction IS NULL))[1] AS note
        FROM public.reservation_transaction t
       WHERE t.id_business = l.o_id_business AND t.type = 'overpayment'
       GROUP BY t.id_reservation
      HAVING SUM(t.amount_in_base_currency) > 0
    ) x
    JOIN public.reservation r ON r.id_business = l.o_id_business AND r.id = x.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_overpaid_bills() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_overpaid_bills() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_overpaid_bills() TO authenticated;
