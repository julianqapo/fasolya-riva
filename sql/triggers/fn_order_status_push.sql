-- fn_order_status_push() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  PUSH RULE: an app order's new step queues its notifications (push_outbox): 'done' tells the customer "your
--           order is ready" and the business's staff who handle online orders; 'cancelled' tells the customer, with the
--           reason they see in the app. It runs for sync pushes too (a hybrid kitchen's "Done" reaches the cloud through
--           sync) and writes only its own cloud-only table, so the pushed rows are still saved exactly as sent (SYNC PUSH
--           SESSION RULE). A step that reaches the cloud more than 30 minutes after it happened queues nothing (PUSH RULE
--           point 4): the customer still sees it in the app. "After it happened" is measured on the shop PC's clock when the step
--           came by sync: its time is moved by how far that clock was from the cloud's (app.sync_clock_skew, set by
--           apply_sync_batch, 0335). Why: a PC 40 minutes behind made every "Done" look late, so no customer was told (the audit's 11).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_order_status_push AFTER INSERT ON order_status FOR EACH ROW WHEN the step is 'done' or 'cancelled'
--           (always, sync pushes included)
-- TABLES:   customer_order_tracking (read), push_outbox (insert)
-- LOCKS:    none (UNIQUE (id_business, event, ref, audience): a retried push queues once)
-- ERRORS:   none: it never stops a sync push.

CREATE FUNCTION public.fn_order_status_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_customer uuid; v_event text := CASE NEW.status WHEN 'done' THEN 'order_done' ELSE 'order_cancelled' END;
BEGIN
  IF NEW.created_at + pg_catalog.make_interval(secs => COALESCE(NULLIF(pg_catalog.current_setting('app.sync_clock_skew', true), '')::double precision, 0))
       < pg_catalog.now() - interval '30 minutes' THEN RETURN NULL; END IF;   -- late (synced after an outage), on the PC's clock
  SELECT t.id_customer INTO v_customer FROM public.customer_order_tracking t
   WHERE t.id_business = NEW.id_business AND t.id = NEW.id_customer_order_tracking;
  IF v_customer IS NOT NULL THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
    VALUES (NEW.id_business, v_event, NEW.id::text, 'customer', v_customer) ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  IF NEW.status = 'done' THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience)
    VALUES (NEW.id_business, v_event, NEW.id::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_order_status_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_order_status_push() FROM PUBLIC;
CREATE TRIGGER trg_order_status_push AFTER INSERT ON public.order_status
  FOR EACH ROW WHEN (NEW.status IN ('done', 'cancelled'))
  EXECUTE FUNCTION public.fn_order_status_push();
