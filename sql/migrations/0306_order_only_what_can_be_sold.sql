-- 0306_order_only_what_can_be_sold
--
-- RUNS ON: cloud
-- WHAT:    get_menu leaves out a dish made here with no kitchen cost, and trg_reservation_order_pending_available refuses an
--          app order or gift wish for one (COST_MISSING), through fn_sale_reasons (0305).
-- WHY:     The customer's menu showed such a dish, the customer ordered it, and staff could not approve it: approval refuses
--          COST_MISSING. The table now holds it too, so a phone that skips the app is refused the same way (DATABASE IS THE
--          GATE; owner, 2026-12-13). Example: Lana orders Ayran from an old menu; she is told at once, not left waiting.
-- SAFE:    No table changes; waiting orders already saved are left as they are (approval still refuses them).
-- MATCHES: sql/rpc/get_menu.sql, sql/triggers/fn_reservation_order_pending_available.sql
-- rpc/get_menu.sql
CREATE OR REPLACE FUNCTION public.get_menu(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in may look at a business by its link; any signed-in
  -- login must be a customer (a POS staff login or the shop PC is still refused)
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'anon' THEN v_me := public.fn_customer_login(); END IF;
  -- CLOSED BUSINESS RULE (0085): the link of a closed business shows "This business is closed", never its menu
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business AND closed_at IS NOT NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_menu', p.id_menu, 'section', m.name, 'name', p.name, 'description', p.description,
           'unit', p.unit, 'price', pp.price, 'available', p.is_prepared OR p.item_left > 0,
           'photos', (SELECT COALESCE(pg_catalog.jsonb_agg(i.cloud_path ORDER BY i.is_main DESC, i.id), '[]'::jsonb) FROM public.product_img i
                       WHERE i.id_business = p.id_business AND i.id_product = p.id AND i.is_uploaded)) ORDER BY m.id, p.id)
    FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
    JOIN public.product_price pp ON pp.id_business = p.id_business AND pp.id_product = p.id
   WHERE p.id_business = p_id_business AND p.is_active AND NOT p.is_deleted
     -- a dish made here with no kitchen cost cannot be ordered (COST_MISSING), so it is not shown (0306; owner, 2026-12-13);
     -- one sold out still is, as "Sold out" (available false)
     AND NOT 'no_cost' = ANY(public.fn_sale_reasons(p.id_business, p.id))), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.get_menu(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_menu(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_menu(bigint) TO authenticated, anon;

-- triggers/fn_reservation_order_pending_available.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_order_pending_available()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = NEW.id_business AND closed_at IS NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', NEW.id_business), 'business', NEW.id_business);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
                  WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_active AND NOT p.is_deleted AND NOT m.is_deleted) THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold now', NEW.id_product), 'product', NEW.id_product);
  END IF;
  -- a dish made here with no kitchen cost: get_menu hides it, and approval would refuse it (0306; owner, 2026-12-13)
  IF 'no_cost' = ANY(public.fn_sale_reasons(NEW.id_business, NEW.id_product)) THEN
    PERFORM public.fn_raise('COST_MISSING', pg_catalog.format('prepared product %s has no cost', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_available() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_available() FROM PUBLIC;
