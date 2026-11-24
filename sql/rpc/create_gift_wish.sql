-- create_gift_wish(p_id_business bigint, p_id_product bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   A seated customer wishes for one item others here can gift (GIFT WISH RULE, restaurants only): one open wish at a
--            time, and not when a gift was already received here this month (business time zone).
-- INPUTS:    the business; the product
-- OUTPUT:    {"id": the wish}
-- TABLES:    business, customer, join_table, product, menu (read), reservation_order_pending (insert; its trigger saves the current
--            price as price_shown, SHOWN PRICE RULE)
-- LOCKS:     the business lock; the one-open-wish UNIQUE rule
-- CHECKS:    a restaurant (INVALID_VALUE); a nickname (NICKNAME_REQUIRED); seated here (NOT_SEATED); an active product
--            in a menu section that is not removed (PRODUCT_UNAVAILABLE, 0085); no open wish (WISH_EXISTS); no gift received this month (WISH_MONTH_USED)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, INVALID_VALUE, NICKNAME_REQUIRED, NOT_SEATED, PRODUCT_UNAVAILABLE, WISH_EXISTS, WISH_MONTH_USED, PRICE_MISSING

CREATE FUNCTION public.create_gift_wish(p_id_business bigint, p_id_product bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'gift wishes are for restaurants', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted AND nickname IS NOT NULL;
  IF NOT FOUND THEN PERFORM public.fn_raise('NICKNAME_REQUIRED', 'choose a nickname first', 'customer', NULL); END IF;
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  PERFORM 1 FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu   -- what get_menu shows (0085)
   WHERE p.id_business = p_id_business AND p.id = p_id_product AND p.is_active AND NOT p.is_deleted AND NOT m.is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', 'this item is not sold now', 'product', p_id_product); END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = p_id_business AND id_customer = v_me AND is_gift_wish AND status = 'pending') THEN
    PERFORM public.fn_raise('WISH_EXISTS', 'you already have an open wish here', 'reservation_order_pending', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order_pending p JOIN public.business b ON b.id = p.id_business
              WHERE p.id_business = p_id_business AND p.id_customer = v_me AND p.is_gift_wish AND p.status = 'approved'
                AND pg_catalog.date_trunc('month', p.approved_at AT TIME ZONE b.timezone) = pg_catalog.date_trunc('month', pg_catalog.now() AT TIME ZONE b.timezone)) THEN
    PERFORM public.fn_raise('WISH_MONTH_USED', 'you already received a gift here this month', 'reservation_order_pending', NULL);
  END IF;
  INSERT INTO public.reservation_order_pending (id_business, id_reservation, order_group, order_type, id_product, quantity, id_customer, is_gift_wish)
  VALUES (p_id_business, v_bill, gen_random_uuid(), 'on_site', p_id_product, 1, v_me, true) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.create_gift_wish(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_gift_wish(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_gift_wish(bigint, bigint) TO authenticated;
