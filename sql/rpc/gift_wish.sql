-- gift_wish(p_id_business bigint, p_id_wish bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   A seated customer at another table gifts a wish: the item will be billed to their bill once staff approve it. One
--            conditional UPDATE, so of two customers tapping at once only one wins.
-- INPUTS:    the business; the wish
-- OUTPUT:    {"id": the wish}
-- TABLES:    join_table (read), reservation_order_pending (update; its trigger saves the price the gifter sees now as
--            price_shown, because the gifter pays it, SHOWN PRICE RULE)
-- LOCKS:     the wish by compare-and-set (… AND status = 'pending' AND id_customer_gifter IS NULL)
-- CHECKS:    seated here (NOT_SEATED); an open wish of another table (WISH_TAKEN)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_SEATED, WISH_TAKEN, PRICE_MISSING (from the trigger)

CREATE FUNCTION public.gift_wish(p_id_business bigint, p_id_wish bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  UPDATE public.reservation_order_pending SET id_reservation_gifter = v_bill, id_customer_gifter = v_me, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_wish AND is_gift_wish AND status = 'pending' AND id_customer_gifter IS NULL
     AND id_reservation <> v_bill AND id_customer <> v_me
   RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('WISH_TAKEN', 'someone was faster, or this wish is no longer open', 'reservation_order_pending', p_id_wish); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.gift_wish(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.gift_wish(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.gift_wish(bigint, bigint) TO authenticated;
