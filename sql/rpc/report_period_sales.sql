-- report_period_sales(p_from timestamptz) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Reports page's sales of a period: how many closed bills had something on them, what they came to after
--            discounts, and how much was discounted. Counted here, so the shop PC never sends the bills themselves.
--            Read by the people the bill's read policy lets in (FINANCE READ RULE: the owner and view_reports).
--            A change made to a closed bill later (a refund, items brought back) counts on the day it was made, never on
--            the day the bill closed (REFUND DAY RULE, 0272): a bill closed in the period counts as it was when it closed,
--            and each later change in the period counts once, at its own time.
-- INPUTS:    p_from   the start of the period the person picked (Today, 7 days, This month, This year)
-- OUTPUT:    {"bills": how many, "total": what they came to, "discounts": total minus what they came to}, base currency.
--            bills: the bills closed in the period with something on them when they closed (an empty bill is not a sale);
--            total and discounts: those bills as they closed, plus every later change made in the period. A period with
--            only a refund in it has a total below 0.
--            How a later change is found: a closed bill always stays balanced (CLOSED BILL BALANCE RULE), so what it came to
--            moves by exactly its money rows that count in reservation.paid ('payment', 'refund', 'write_off', 'debt')
--            created after it closed, and its total by its lines added or taken off after it closed.
-- TABLES:    reservation, reservation_transaction, reservation_order (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or view_reports (NO_PERMISSION, FINANCE READ RULE); a time (INVALID_VALUE)
-- CALLED BY: staff app: Reports (shared/services/supabase/reports.ts, load)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.report_period_sales(p_from timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission view_reports needed to read the sales', 'staff', l.o_id_staff);
  END IF;
  IF p_from IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time', NULL, NULL);
  END IF;

  -- REFUND DAY RULE (0272). Example: a 30,000 bill closed Monday; on Wednesday 10,000 goes back in cash. Monday stays
  -- 30,000 and Wednesday shows −10,000; before, Monday quietly fell to 20,000 and Wednesday showed nothing.
  WITH c AS (            -- the bills closed in the period
    SELECT r.id, r.total, r.final_total, r.discharged_at FROM public.reservation r
     WHERE r.id_business = l.o_id_business AND r.is_discharged AND r.discharged_at >= p_from),
  moved AS (             -- the bills changed in the period after they closed: a money row, or a line taken off
    SELECT r.id, r.discharged_at FROM public.reservation_transaction t
      JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
     WHERE t.id_business = l.o_id_business AND t.created_at >= p_from AND r.is_discharged AND t.created_at > r.discharged_at
    UNION
    SELECT r.id, r.discharged_at FROM public.reservation_order o
      JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
     WHERE o.id_business = l.o_id_business AND o.deleted_at >= p_from AND r.is_discharged AND o.deleted_at > r.discharged_at),
  x AS (SELECT id, discharged_at FROM c UNION SELECT id, discharged_at FROM moved),
  late AS (              -- every change after the close of those bills: f to what it came to, v to its total
    SELECT x.id, t.created_at AS at, t.amount_in_base_currency AS f, 0::numeric AS v
      FROM x JOIN public.reservation_transaction t ON t.id_business = l.o_id_business AND t.id_reservation = x.id
     WHERE t.created_at > x.discharged_at AND t.type IN ('payment', 'refund', 'write_off', 'debt')
    UNION ALL
    SELECT x.id, o.created_at, 0, pg_catalog.round(o.quantity * o.price_sell, 3)
      FROM x JOIN public.reservation_order o ON o.id_business = l.o_id_business AND o.id_reservation = x.id
     WHERE o.created_at > x.discharged_at
    UNION ALL
    SELECT x.id, o.deleted_at, 0, -pg_catalog.round(o.quantity * o.price_sell, 3)
      FROM x JOIN public.reservation_order o ON o.id_business = l.o_id_business AND o.id_reservation = x.id
     WHERE o.is_deleted AND o.deleted_at > x.discharged_at),
  closed AS (            -- each bill closed in the period as it was when it closed
    SELECT c.total - COALESCE(sum(late.v), 0) AS total, c.final_total - COALESCE(sum(late.f), 0) AS final_total
      FROM c LEFT JOIN late ON late.id = c.id
     GROUP BY c.id, c.total, c.final_total),
  later AS (             -- every change made in the period after its bill closed (to a bill closed in it, or before)
    SELECT COALESCE(sum(f), 0) AS f, COALESCE(sum(v), 0) AS v FROM late WHERE at >= p_from)
  SELECT pg_catalog.jsonb_build_object(
           'bills', (SELECT count(*) FROM closed WHERE total > 0)::bigint,
           'total', (SELECT COALESCE(sum(final_total), 0) FROM closed) + later.f,
           'discounts', (SELECT COALESCE(sum(total - final_total), 0) FROM closed) + later.v - later.f)
    INTO v_out
    FROM later;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.report_period_sales(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.report_period_sales(timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_period_sales(timestamptz) TO authenticated;
