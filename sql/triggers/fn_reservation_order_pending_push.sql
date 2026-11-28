-- fn_reservation_order_pending_push() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  PUSH RULE: a customer's new online order queues one "new online order" notification for the business's staff
--           who handle online orders, and the owner (push_outbox, audience 'staff'). One checkout is many lines with the
--           same order_group: the first line queues it, the others find it there (UNIQUE). A gift wish is not an order to
--           approve, so it queues nothing.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_order_pending_push AFTER INSERT ON reservation_order_pending FOR EACH ROW WHEN the line is a
--           waiting order, not a gift wish
-- TABLES:   push_outbox (insert)
-- LOCKS:    none (UNIQUE (id_business, event, ref, audience): one row per checkout)
-- ERRORS:   none

CREATE FUNCTION public.fn_reservation_order_pending_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.push_outbox (id_business, event, ref, audience)
  VALUES (NEW.id_business, 'online_order', NEW.order_group::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_push() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_push AFTER INSERT ON public.reservation_order_pending
  FOR EACH ROW WHEN (NEW.status = 'pending' AND NOT NEW.is_gift_wish)
  EXECUTE FUNCTION public.fn_reservation_order_pending_push();
