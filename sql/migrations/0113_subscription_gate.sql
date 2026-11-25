-- 0113_subscription_gate
--
-- RUNS ON: both
-- WHAT:    SUBSCRIPTION RULE, the part on both servers:
--          - business.subscribed_until: until when the business may use the cloud (a cache kept by the cloud from
--            business_subscription, 0114; always NULL on the local server, where it is never read);
--          - fn_require_subscription: on the cloud, refuses with SUBSCRIPTION_EXPIRED when no paid time is left; on the
--            local server it does nothing (the local version is free);
--          - fn_require_subscription_row and its BEFORE INSERT triggers on reservation, booking, supplier, invoice and
--            product (skipping sync pushes): on the cloud, an unpaid business adds no new bill, booking, supplier, invoice
--            or product, whichever function tries (DATABASE IS THE GATE RULE).
-- WHY:     Owner's decision, 2026-11-25: each business pays a monthly fee for the cloud, after one free month. Unpaid, the
--          cloud refuses what starts something new; what is already open is finished as usual. Example: Riva's paid time
--          ends at 21:00 on Friday; her 10 open tables are served, paid and closed, but no 11th table is opened on the cloud.
--          Her shop PC (hybrid) keeps working fully: there these triggers do nothing.
-- MATCHES: sql/tables/business.sql, sql/rpc/fn_require_subscription.sql, sql/triggers/fn_require_subscription_row.sql,
--          the TRIGGERS lines of sql/tables/reservation.sql, booking.sql, supplier.sql, invoice.sql, product.sql;
--          sql/RULES.md SUBSCRIPTION RULE

-- tables/business.sql: a new nullable column, no rule on old rows (SAFE CONSTRAINT RULE)
ALTER TABLE public.business ADD COLUMN subscribed_until timestamptz NULL;

-- rpc/fn_require_subscription.sql
CREATE FUNCTION public.fn_require_subscription(p_id_business bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business AND subscribed_until > pg_catalog.now()) THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED',
      pg_catalog.format('business %s has no paid time left: subscribe to use this on the cloud', p_id_business), 'business', p_id_business);
  END IF;
END
$$;
ALTER FUNCTION public.fn_require_subscription(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_require_subscription(bigint) FROM PUBLIC;

-- triggers/fn_require_subscription_row.sql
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
