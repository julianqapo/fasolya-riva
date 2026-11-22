-- 0046_line_done_needs_open_bill
--
-- RUNS ON: both
-- WHAT:    set_line_done locks the line's bill first and refuses a closed bill (BILL_CLOSED).
-- WHY:     REQUEST VALIDATION RULE: once a bill is closed, nobody changes anything on it. Example: table 5 pays and
--          leaves at 21:00; at 21:02 a cook on a tablet that had not refreshed taps "Not ready" on their burger, and it
--          came back on the kitchen's list. Found by the attack plan, round 2 (G2).
-- MATCHES: sql/rpc/set_line_done.sql

CREATE OR REPLACE FUNCTION public.set_line_done(p_id_reservation_order bigint, p_is_done boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_closed boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  -- the bill first, locked, so a close at the same second waits (LOCK BEFORE READ); a line never moves to another bill (LINE_LOCKED)
  SELECT r.is_discharged INTO v_closed FROM public.reservation r
   WHERE r.id_business = l.o_id_business
     AND r.id = (SELECT o.id_reservation FROM public.reservation_order o WHERE o.id_business = l.o_id_business AND o.id = p_id_reservation_order)
     FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order line not found', 'reservation_order', p_id_reservation_order); END IF;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation_order', p_id_reservation_order); END IF;
  UPDATE public.reservation_order SET is_done = COALESCE(p_is_done, true), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND (id = p_id_reservation_order OR parent_order_id = p_id_reservation_order) AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order line not found', 'reservation_order', p_id_reservation_order); END IF;
  v_id := p_id_reservation_order;
  PERFORM public.fn_log(l.o_id_business, 'reservation_order', v_id, 'update', pg_catalog.jsonb_build_object('is_done', p_is_done), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_line_done(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_line_done(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_line_done(bigint, boolean) TO authenticated;
