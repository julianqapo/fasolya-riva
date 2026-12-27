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
-- ERRORS:   NUMBER_TOO_BIG (the bill total or profit above 10^15, NUMBER LIMIT RULE, 0433).

CREATE FUNCTION public.fn_reservation_apply_line()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sign integer; v_sell numeric; v_cost numeric; v_dcost numeric; r public.reservation%ROWTYPE;
  dsc public.reservation_discount%ROWTYPE; v_total numeric; v_final numeric;
  v_profit numeric; v_final_profit numeric;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  IF TG_OP = 'UPDATE' AND NOT (OLD.is_deleted = false AND NEW.is_deleted = true) THEN
    -- correct_batch changed price_buy: only the profit moves (the customer pays price_sell)
    v_dcost := pg_catalog.round(NEW.quantity * NEW.price_buy, 3) - pg_catalog.round(OLD.quantity * OLD.price_buy, 3);
    v_profit := r.profit - v_dcost;
    v_final_profit := r.final_profit - v_dcost;
    -- NUMBER LIMIT RULE (0433): guard against cumulative profit overflow when magnitude grows
    IF pg_catalog.abs(v_profit) > pg_catalog.abs(r.profit) THEN PERFORM public.fn_check_amount(v_profit, 'reservation', NEW.id_reservation); END IF;
    IF pg_catalog.abs(v_final_profit) > pg_catalog.abs(r.final_profit) THEN PERFORM public.fn_check_amount(v_final_profit, 'reservation', NEW.id_reservation); END IF;
    UPDATE public.reservation SET profit = v_profit, final_profit = v_final_profit, updated_at = pg_catalog.now()
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
    RETURN NULL;
  END IF;
  v_sign := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  v_sell := pg_catalog.round(NEW.quantity * NEW.price_sell, 3);
  v_cost := pg_catalog.round(NEW.quantity * NEW.price_buy, 3);
  SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation;
  v_total := r.total + v_sign * v_sell;
  v_final := public.discount_applied(v_total, dsc.type, dsc.value);
  v_profit := r.profit + v_sign * (v_sell - v_cost);
  v_final_profit := v_final - ((r.total - r.profit) + v_sign * v_cost);
  -- NUMBER LIMIT RULE (0433): each line is within the limit, their sum on one bill may not be
  IF v_sign > 0 THEN
    PERFORM public.fn_check_amount(v_total, 'reservation', NEW.id_reservation);
    PERFORM public.fn_check_amount(v_final, 'reservation', NEW.id_reservation);
    PERFORM public.fn_check_amount(v_profit, 'reservation', NEW.id_reservation);
    PERFORM public.fn_check_amount(v_final_profit, 'reservation', NEW.id_reservation);
  END IF;
  UPDATE public.reservation
     SET total = v_total,
         profit = v_profit,
         final_total = v_final,
         final_profit = v_final_profit,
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
