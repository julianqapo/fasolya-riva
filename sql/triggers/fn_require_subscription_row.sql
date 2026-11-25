-- fn_require_subscription_row() RETURNS trigger
--
-- RUNS ON:  both (fn_require_subscription does nothing on the local server)
-- PURPOSE:  DATABASE IS THE GATE RULE for the SUBSCRIPTION RULE: on the cloud, a new row of the tables an unpaid business may
--           no longer add is refused by the table itself, whichever function (or a future one) inserts it. One function
--           for every such table. The functions that insert these rows are the only ones blocked: everything already
--           started keeps working (an open bill gets more dishes, payments and is closed; a supplier invoice is paid).
--           Example: Riva's paid time ends at 21:00; at 21:05 a waiter taps "New table" on restaurant.fasolya.com and is
--           refused, but the 10 tables already open are served, paid and closed as usual.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_<table>_subscription BEFORE INSERT FOR EACH ROW on reservation, booking, supplier, invoice and product (both
--           servers, skips sync pushes like every group-1 trigger) and on reservation_order_pending, join_table and
--           customer_chat (cloud only)
-- TABLES:   business (read, through fn_require_subscription), filtered by the row's own id_business
-- LOCKS:    none of its own: every inserter of these tables holds the business lock (fn_require_subscription)
-- ERRORS:   SUBSCRIPTION_EXPIRED.

CREATE FUNCTION public.fn_require_subscription_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_require_subscription(NEW.id_business);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_require_subscription_row() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_require_subscription_row() FROM PUBLIC;
DO $$
DECLARE t text;
BEGIN
  -- group 1 tables: on both servers, skipping sync pushes (SYNC PUSH SESSION RULE)
  FOREACH t IN ARRAY ARRAY['reservation', 'booking', 'supplier', 'invoice', 'product'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_subscription BEFORE INSERT ON public.%1$I FOR EACH ROW '
      'WHEN (pg_catalog.current_setting(''app.sync_push'', true) IS DISTINCT FROM ''on'' OR CURRENT_USER <> ''fasolya_sync_apply''::name) '
      'EXECUTE FUNCTION public.fn_require_subscription_row()', t);
  END LOOP;
END $$;
-- cloud only (0114): reservation_order_pending, join_table, customer_chat
--   CREATE TRIGGER trg_<table>_subscription BEFORE INSERT ON public.<table> FOR EACH ROW EXECUTE FUNCTION public.fn_require_subscription_row();
