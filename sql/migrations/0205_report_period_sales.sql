-- 0205_report_period_sales
--
-- RUNS ON: both
-- WHAT:    New report_period_sales: the Reports page's sales of a period, counted in the database.
-- WHY:     The page used to read up to 5,000 closed bills and add them up in the browser. A shop PC now sends at most
--          100 rows in one table answer, so that read is refused, and a busy evening would have been shortened.
--          Example: Friday's report asks for the year's bills; the PC builds every row, the tablets show "server
--          offline", and the kitchen tickets stop. The bills stay in the database. The page gets the three numbers.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/report_period_sales.sql

-- sql/rpc/report_period_sales.sql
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
