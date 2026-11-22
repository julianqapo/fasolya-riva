-- fn_reservation_apply_line() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Adds a new line to its bill's total, profit, final_total and final_profit, takes a cancelled line
--           off again by exactly the same rounded amount, and fixes only the profit when correct_batch
--           changes an active line's cost. Never adds up every line again, so an empty bill is 0.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_order_apply_insert AFTER INSERT; trg_reservation_order_apply_cancel AFTER UPDATE
--           WHEN cancelled; trg_reservation_order_apply_cost AFTER UPDATE WHEN price_buy changes on an
--           active line; ON reservation_order FOR EACH ROW
-- TABLES:   reservation (lock, update), reservation_discount (read)
-- LOCKS:    the bill row FOR UPDATE, then reads its discount
-- ERRORS:   none.

CREATE FUNCTION public.fn_reservation_apply_line()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sign integer; v_sell bigint; v_cost bigint; v_dcost bigint; r public.reservation%ROWTYPE;
  dsc public.reservation_discount%ROWTYPE; v_total bigint; v_final bigint;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  IF TG_OP = 'UPDATE' AND NOT (OLD.is_deleted = false AND NEW.is_deleted = true) THEN
    -- correct_batch changed price_buy: only the profit moves (the customer pays price_sell)
    v_dcost := pg_catalog.round(NEW.quantity * NEW.price_buy)::bigint - pg_catalog.round(OLD.quantity * OLD.price_buy)::bigint;
    UPDATE public.reservation SET profit = profit - v_dcost, final_profit = final_profit - v_dcost, updated_at = pg_catalog.now()
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
    RETURN NULL;
  END IF;
  v_sign := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  v_sell := pg_catalog.round(NEW.quantity * NEW.price_sell)::bigint;
  v_cost := pg_catalog.round(NEW.quantity * NEW.price_buy)::bigint;
  SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation;
  v_total := r.total + v_sign * v_sell;
  v_final := public.discount_applied(v_total, dsc.type, dsc.value);
  UPDATE public.reservation
     SET total = v_total,
         profit = r.profit + v_sign * (v_sell - v_cost),
         final_total = v_final,
         final_profit = v_final - ((r.total - r.profit) + v_sign * v_cost),
         updated_at = pg_catalog.now()
   WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_apply_line() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_apply_line() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_apply_insert AFTER INSERT ON public.reservation_order
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_apply_line();
CREATE TRIGGER trg_reservation_order_apply_cancel AFTER UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.is_deleted = false AND NEW.is_deleted = true)) EXECUTE FUNCTION public.fn_reservation_apply_line();
CREATE TRIGGER trg_reservation_order_apply_cost AFTER UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.price_buy IS DISTINCT FROM NEW.price_buy AND NEW.is_deleted = false)
 ) EXECUTE FUNCTION public.fn_reservation_apply_line();
