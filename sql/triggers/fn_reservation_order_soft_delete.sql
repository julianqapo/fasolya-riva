-- fn_reservation_order_soft_delete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Cancelling a line (is_deleted false → true): locks the bill, refuses a line of a closed bill unless
--           return_items is running (CLOSED BILL RULE, flag app.bill_correction), refuses a split child cancelled on
--           its own, cancels a parent's children first, reverses the line's sold movements so the stock
--           goes back, and for a wasted line records the same quantity as damaged on the same batch
--           (WASTED LINE RULE). Stamps deleted_at.
-- KIND:     GUARD and COMPUTE
-- ATTACHED: trg_reservation_order_soft_delete BEFORE UPDATE ON reservation_order FOR EACH ROW
--           WHEN (OLD.is_deleted = false AND NEW.is_deleted = true)
-- TABLES:   reservation (lock), reservation_order (update children), product_finish_movement (read, insert)
-- LOCKS:    the bill row FOR UPDATE, then the product FOR UPDATE (bill → product → batch); the movements lock their batches
-- ERRORS:   BILL_CLOSED, SPLIT_CHILD.

CREATE FUNCTION public.fn_reservation_order_soft_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE m record; v_closed boolean;
BEGIN
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  -- CLOSED BILL RULE (DATABASE IS THE GATE RULE): a line of a closed bill is cancelled only by return_items, whichever
  -- function tries. The balance check alone misses a free line or a bill at 0, whose total does not move.
  PERFORM 1 FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id_product FOR UPDATE;
  IF v_closed AND COALESCE(pg_catalog.current_setting('app.bill_correction', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s.%s is closed: its lines come back only through return_items',
      NEW.id_business, NEW.id_reservation), 'reservation_order', NEW.id);
  END IF;
  IF NEW.parent_order_id IS NOT NULL AND pg_catalog.pg_trigger_depth() = 1 THEN
    PERFORM public.fn_raise('SPLIT_CHILD',
      pg_catalog.format('cannot cancel split child %s.%s on its own; cancel line %s', NEW.id_business, NEW.id, NEW.parent_order_id),
      'reservation_order', NEW.id);
  END IF;
  IF NEW.parent_order_id IS NULL THEN
    UPDATE public.reservation_order
       SET is_deleted = true, is_wasted = NEW.is_wasted, deleted_by_staff = NEW.deleted_by_staff
     WHERE id_business = NEW.id_business AND parent_order_id = NEW.id AND is_deleted = false;
  END IF;
  FOR m IN
    SELECT pm.id, pm.id_product_finish, pm.quantity FROM public.product_finish_movement pm
     WHERE pm.id_business = NEW.id_business AND pm.id_reservation_order = NEW.id AND pm.type = 'sold'
       AND pm.quantity > 0
       AND NOT EXISTS (SELECT 1 FROM public.product_finish_movement r
                        WHERE r.id_business = pm.id_business AND r.id_reversed_movement = pm.id)
  LOOP
    INSERT INTO public.product_finish_movement
      (id_business, id_product_finish, type, quantity, id_staff, id_reversed_movement, id_reservation_order, note)
    VALUES (NEW.id_business, m.id_product_finish, 'sold', -m.quantity, NULL, m.id, NEW.id, 'auto-reversal: order line cancelled');
    IF NEW.is_wasted THEN
      INSERT INTO public.product_finish_movement
        (id_business, id_product_finish, type, quantity, id_staff, id_reservation_order, note)
      VALUES (NEW.id_business, m.id_product_finish, 'damaged', m.quantity, NEW.deleted_by_staff, NEW.id, 'wasted: order line cancelled');
    END IF;
  END LOOP;
  NEW.deleted_at := pg_catalog.now();
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_soft_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_soft_delete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_soft_delete BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.is_deleted = false AND NEW.is_deleted = true)) EXECUTE FUNCTION public.fn_reservation_order_soft_delete();
