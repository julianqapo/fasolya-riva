-- 0272_refund_counts_on_its_own_day
--
-- RUNS ON: both
-- WHAT:    report_period_sales counts a change made to a closed bill after it closed (a refund, items brought back, a
--          correction) in the period it was made, by its own time; a bill closed in the period counts as it was when it
--          closed. A new index on reservation_order (id_business, deleted_at) finds the lines taken off in a period.
-- WHY:     The drawer is short on the day the money leaves. Example: a 30,000 bill closed Monday, 10,000 back in cash on
--          Wednesday: Monday quietly fell to 20,000 and Wednesday showed nothing (REFUND DAY RULE).
-- SAFE:    A read function, same inputs and output keys; the index is new. No saved row changes.
-- MATCHES: sql/rpc/report_period_sales.sql; sql/tables/reservation_order.sql (reservation_order_deleted_idx);
--          sql/RULES.md REFUND DAY RULE

CREATE INDEX reservation_order_deleted_idx ON public.reservation_order (id_business, deleted_at)
  WHERE deleted_at IS NOT NULL;

-- rpc/report_period_sales.sql
CREATE OR REPLACE FUNCTION public.report_period_sales(p_from timestamptz)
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
