-- fn_order_status_validate_transition() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Only the next valid step of a delivery or takeaway order is accepted (CUSTOMER ORDER TRACKING
--           STATUS RULES): preparing first, then done, then shipping → delivered (delivery) or picked_up
--           (takeaway); cancelled only from preparing or done.
-- KIND:     GUARD
-- ATTACHED: trg_order_status_validate_transition BEFORE INSERT ON order_status FOR EACH ROW
-- TABLES:   customer_order_tracking (lock, read)
-- LOCKS:    the tracking row FOR UPDATE (two taps at the same second: the second waits, then is refused)
-- ERRORS:   NOT_FOUND, STATUS_ALREADY_CHANGED.

CREATE FUNCTION public.fn_order_status_validate_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_curr public.order_step; v_type public.order_type;
BEGIN
  SELECT status, order_type INTO v_curr, v_type FROM public.customer_order_tracking
   WHERE id_business = NEW.id_business AND id = NEW.id_customer_order_tracking FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('order tracking %s not found', NEW.id_customer_order_tracking),
      'customer_order_tracking', NEW.id_customer_order_tracking);
  END IF;
  IF (v_curr IS NULL AND NEW.status = 'preparing')
     OR (v_curr = 'preparing' AND NEW.status = 'done')
     OR (v_curr = 'done' AND NEW.status = 'shipping' AND v_type = 'delivery')
     OR (v_curr = 'done' AND NEW.status = 'picked_up' AND v_type = 'takeaway')
     OR (v_curr = 'shipping' AND NEW.status = 'delivered' AND v_type = 'delivery')
     OR (v_curr IN ('preparing', 'done') AND NEW.status = 'cancelled') THEN
    RETURN NEW;
  END IF;
  PERFORM public.fn_raise('STATUS_ALREADY_CHANGED',
    pg_catalog.format('invalid order step %s -> %s for %s', COALESCE(v_curr::text, 'none'), NEW.status, v_type),
    'customer_order_tracking', NEW.id_customer_order_tracking);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_order_status_validate_transition() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_order_status_validate_transition() FROM PUBLIC;

CREATE TRIGGER trg_order_status_validate_transition BEFORE INSERT ON public.order_status
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_order_status_validate_transition();
