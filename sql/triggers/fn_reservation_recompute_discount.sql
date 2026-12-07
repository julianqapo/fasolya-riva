-- fn_reservation_recompute_discount() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  When a bill's discount is added, changed or removed, recomputes final_total and final_profit
--           from the stored total and cost. The app never writes the total.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_discount_recompute AFTER INSERT OR UPDATE OR DELETE ON reservation_discount FOR EACH ROW
-- TABLES:   reservation (lock, update), reservation_discount (read)
-- LOCKS:    the bill row FOR UPDATE
-- ERRORS:   none.

CREATE FUNCTION public.fn_reservation_recompute_discount()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint := COALESCE(NEW.id_business, OLD.id_business);
  v_res bigint := COALESCE(NEW.id_reservation, OLD.id_reservation);
  r public.reservation%ROWTYPE; dsc public.reservation_discount%ROWTYPE; v_final numeric;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = v_biz AND id = v_res FOR UPDATE;
  SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = v_biz AND id_reservation = v_res;
  v_final := public.discount_applied(r.total, dsc.type, dsc.value);
  UPDATE public.reservation SET final_total = v_final, final_profit = v_final - (r.total - r.profit), updated_at = pg_catalog.now()
   WHERE id_business = v_biz AND id = v_res;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_recompute_discount() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_recompute_discount() FROM PUBLIC;

CREATE TRIGGER trg_reservation_discount_recompute AFTER INSERT OR UPDATE OR DELETE ON public.reservation_discount
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_recompute_discount();
