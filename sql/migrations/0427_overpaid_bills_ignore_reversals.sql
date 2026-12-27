-- 0427_overpaid_bills_ignore_reversals
--
-- RUNS ON: both
-- WHAT:    list_overpaid_bills excludes cancellation reversal rows (id_reversed_transaction IS NULL) when picking the
--          overpaid bill's paid_at and note.
-- WHY:     Cancelling a negative overpayment return creates a positive reversal row; without filtering reversals out,
--          list_overpaid_bills showed the cancellation timestamp and note instead of the original online payment.
-- SAFE:    Replaces list_overpaid_bills with unchanged signature.
-- MATCHES: sql/rpc/list_overpaid_bills.sql

-- rpc/list_overpaid_bills.sql
CREATE OR REPLACE FUNCTION public.list_overpaid_bills()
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
