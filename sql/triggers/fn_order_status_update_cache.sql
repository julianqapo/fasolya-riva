-- fn_order_status_update_cache() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  customer_order_tracking.status is the latest order_status step; this is its one writer.
-- KIND:     COMPUTE
-- ATTACHED: trg_order_status_update_cache AFTER INSERT ON order_status FOR EACH ROW
-- TABLES:   customer_order_tracking (update)
-- LOCKS:    the tracking row (already locked by the validate trigger)
-- ERRORS:   none.

CREATE FUNCTION public.fn_order_status_update_cache()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.customer_order_tracking SET status = NEW.status
   WHERE id_business = NEW.id_business AND id = NEW.id_customer_order_tracking;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_order_status_update_cache() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_order_status_update_cache() FROM PUBLIC;

CREATE TRIGGER trg_order_status_update_cache AFTER INSERT ON public.order_status
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_order_status_update_cache();
