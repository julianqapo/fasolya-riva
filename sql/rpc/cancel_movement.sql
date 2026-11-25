-- cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Undoes a damage, write-off, consumption or return with a reversal movement: the units go back into
--            the batch (and a return back onto its invoice). That includes damage written because a line was
--            wasted or came back broken: the line stays cancelled, the units go back. A sale is undone only by
--            cancelling its order line.
-- INPUTS:    the movement; a note
-- OUTPUT:    {"cancelled": id of the reversal}
-- TABLES:    product_finish (lock), product_finish_movement (read, insert), log
-- LOCKS:     business lock and staff row; the product FOR UPDATE, then the batch FOR UPDATE
-- CHECKS:    permission 'stock_loss'; movement in this business (NOT_FOUND), not a reversal (ALREADY_A_REVERSAL), not
--            already reversed (ALREADY_CANCELLED), not a sale (MOVEMENT_LINKED, by trigger)
-- CALLED BY: stock page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Not keyed: a second cancel finds the movement reversed.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_A_REVERSAL, ALREADY_CANCELLED, MOVEMENT_LINKED

CREATE FUNCTION public.cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.product_finish_movement%ROWTYPE; v_id bigint; v_prod bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id = p_id_product_finish_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', p_id_product_finish_movement),
      'product_finish_movement', p_id_product_finish_movement);
  END IF;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = o.id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', o.id_product_finish), 'product_finish', o.id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  PERFORM 1 FROM public.product_finish WHERE id_business = l.o_id_business AND id = o.id_product_finish FOR UPDATE;
  IF o.id_reversed_movement IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this movement is itself a reversal', 'product_finish_movement', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id_reversed_movement = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this movement is already reversed', 'product_finish_movement', o.id);
  END IF;
  INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff, id_reversed_movement, note)
  VALUES (l.o_id_business, o.id_product_finish, o.type, -o.quantity, l.o_id_staff, o.id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish_movement', o.id, 'insert',
    pg_catalog.jsonb_build_object('reversed_by', v_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_movement(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_movement(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_movement(bigint, text) TO authenticated;
