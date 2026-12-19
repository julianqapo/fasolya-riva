-- cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Undoes a damage, write-off, consumption or return with a reversal movement: the units go back into
--            the batch (and a return back onto its invoice). That includes damage written because a line was
--            wasted or came back broken: the line stays cancelled, the units go back. A sale is undone only by
--            cancelling its order line.
-- INPUTS:    the movement; a note; p_request_key (REQUEST KEY RULE, 0248): "Try again" after a lost reply returns the first result
--            instead of ALREADY_CANCELLED. Last and with a default, so an app on the version before (no key) still cancels
--            as before (Going back).
-- OUTPUT:    {"cancelled": id of the reversal}
-- TABLES:    request_key, product_finish (lock), product_finish_movement (read, insert), log; a return's invoice (update, by
--            trigger: its units go back onto it)
-- LOCKS:     business lock and staff row, request_key; the product FOR UPDATE, then the batch FOR UPDATE; for a return,
--            the invoice FOR UPDATE, then its supplier FOR SHARE (by trigger)
-- CHECKS:    permission 'stock_loss'; movement in this business (NOT_FOUND), not a reversal (ALREADY_A_REVERSAL), not
--            already reversed (ALREADY_CANCELLED), not a sale (MOVEMENT_LINKED, by trigger)
-- CALLED BY: Inventory (a stock out), and a supplier's page (a return, under its invoice's line; owner, 2026-12-19)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0248); without a key a second cancel finds the row cancelled.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_A_REVERSAL, ALREADY_CANCELLED, MOVEMENT_LINKED, REQUEST_KEY_REUSED,
--            SUPPLIER_REMOVED (a return on an invoice of a removed supplier, by the table: 0259),
--            PRODUCT_REMOVED (stock going back on a removed product, by trigger: REMOVED PRODUCT RULE, 0346)

CREATE FUNCTION public.cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.product_finish_movement%ROWTYPE; v_id bigint; v_prod bigint; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_movement', pg_catalog.jsonb_build_object('t', p_id_product_finish_movement));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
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
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('cancelled', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_movement(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_movement(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_movement(bigint, text, uuid) TO authenticated;
