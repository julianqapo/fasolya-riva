-- 0073_price_shown_on_app_orders
--
-- RUNS ON: cloud
-- WHAT:    reservation_order_pending gets price_shown, filled by the new trigger trg_reservation_order_pending_price
--          with the product's price when a line is ordered, and when a gift wish is gifted; kept otherwise. Waiting
--          rows from before get their product's current price first (SAFE CONSTRAINT RULE: no old row breaks the new
--          CHECK, which is added NOT VALID). approve_online_order_cloud passes price_shown to approve_online_order.
-- WHY:     SHOWN PRICE RULE. Example: Sara orders two shawarmas at 5,000 at 19:00; the owner raises the price to 6,000
--          at 19:10; at 19:12 her bill would say 12,000 with nothing to show what she was told. Now the approval is
--          refused (PRICE_CHANGED, 0074) and she orders again.
--          The table is cloud only and never synced, so the CHECK comes in this one update.
-- MATCHES: sql/tables/reservation_order_pending.sql, sql/triggers/fn_reservation_order_pending_price.sql,
--          sql/rpc/approve_online_order_cloud.sql, sql/RULES.md SHOWN PRICE RULE

ALTER TABLE public.reservation_order_pending ADD COLUMN price_shown bigint NULL;
-- the rows already saved: the price they would be billed at today, before the trigger exists (it would keep NULL)
UPDATE public.reservation_order_pending o SET price_shown = COALESCE(
  (SELECT pp.price FROM public.product_price pp WHERE pp.id_business = o.id_business AND pp.id_product = o.id_product), 0);
ALTER TABLE public.reservation_order_pending ADD CONSTRAINT reservation_order_pending_price_shown_check
  CHECK (price_shown IS NOT NULL AND price_shown >= 0) NOT VALID;

-- triggers/fn_reservation_order_pending_price.sql
CREATE FUNCTION public.fn_reservation_order_pending_price()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' OR (NEW.id_customer_gifter IS NOT NULL AND OLD.id_customer_gifter IS NULL) THEN
    SELECT price INTO NEW.price_shown FROM public.product_price
     WHERE id_business = NEW.id_business AND id_product = NEW.id_product FOR SHARE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('PRICE_MISSING', pg_catalog.format('product %s has no price', NEW.id_product), 'product', NEW.id_product);
    END IF;
  ELSE
    NEW.price_shown := OLD.price_shown;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_price() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_price() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_price BEFORE INSERT OR UPDATE ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_price();

-- rpc/approve_online_order_cloud.sql
CREATE OR REPLACE FUNCTION public.approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; f public.reservation_order_pending%ROWTYPE; v_lines jsonb; v_res jsonb := '{}'::jsonb; v_rej bigint[]; v_n integer;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  PERFORM 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id FOR UPDATE;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 OR EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group
       AND (status <> 'pending' OR (is_gift_wish AND id_customer_gifter IS NULL))) THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'this order was cancelled or handled already', 'reservation_order_pending', NULL);
  END IF;
  SELECT pg_catalog.array_agg((x ->> 'id')::bigint) INTO v_rej FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x WHERE pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '') THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'give a reason for each unticked item', 'reservation_order_pending', NULL);
  END IF;
  SELECT * INTO f FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id LIMIT 1;
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity, 'note', note,
           'price_shown', price_shown) ORDER BY id)
    INTO v_lines FROM public.reservation_order_pending
   WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  IF v_lines IS NOT NULL THEN
    IF f.is_gift_wish THEN
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, 'on_site', f.id_customer_gifter, f.id_reservation_gifter,
        NULL, NULL, f.id_reservation);
    ELSE
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, f.order_type, f.id_customer, f.id_reservation,
        f.delivery_phone, f.delivery_address, NULL);
    END IF;
    UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  END IF;
  UPDATE public.reservation_order_pending p SET status = 'rejected', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(),
         rejected_reason = x ->> 'reason', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x
   WHERE p.id_business = l.o_id_business AND p.order_group = p_order_group AND p.id = (x ->> 'id')::bigint;
  RETURN v_res || pg_catalog.jsonb_build_object('rejected', pg_catalog.to_jsonb(COALESCE(v_rej, '{}')));
END
$$;
