-- set_line_done(p_id_reservation_order bigint, p_is_done boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The kitchen marks a line ready (or not yet). close_bill marks every line done itself.
-- INPUTS:    the parent line; done or not
-- OUTPUT:    {"id": the row}
-- TABLES:    reservation_order (update), log
-- LOCKS:     business lock and staff row; the line's rows (one UPDATE)
-- CHECKS:    permission 'take_orders'; an active line in this business (NOT_FOUND)
-- CALLED BY: kitchen screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.set_line_done(p_id_reservation_order bigint, p_is_done boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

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
