-- report_period_sales(p_from timestamptz) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Reports page's sales of a period: how many closed bills had something on them, what they came to after
--            discounts, and how much was discounted. Counted here, so the shop PC never sends the bills themselves.
--            Read by the people the bill's read policy lets in (FINANCE READ RULE: the owner and view_reports).
-- INPUTS:    p_from   the start of the period the person picked (Today, 7 days, This month, This year)
-- OUTPUT:    {"bills": how many, "total": their final totals, "discounts": total minus final total}
--            an empty bill (total 0) is not a sale; a bill counts when it was paid (discharged_at), in the base currency
-- TABLES:    reservation (read)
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

  SELECT pg_catalog.jsonb_build_object(
           'bills', count(*)::bigint,
           'total', COALESCE(sum(r.final_total), 0),
           'discounts', COALESCE(sum(r.total - r.final_total), 0))
    INTO v_out
    FROM public.reservation r
   WHERE r.id_business = l.o_id_business AND r.is_discharged AND r.total > 0 AND r.discharged_at >= p_from;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.report_period_sales(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.report_period_sales(timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_period_sales(timestamptz) TO authenticated;
