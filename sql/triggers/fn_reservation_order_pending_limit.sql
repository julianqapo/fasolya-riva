-- fn_reservation_order_pending_limit() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ORDER FLOOD RULE (0395; owner, 2026-12-22): one customer has at most 3 takeaway and delivery orders waiting at one
--           business, and sends it at most 10 in 30 minutes, whatever became of them. One more is refused (TOO_MANY_ORDERS) and
--           nothing is saved. Whole orders count, never dishes. Orders at a table never count: the customer sits at an open bill,
--           and a family may send round after round before the waiter answers. Gift wishes neither.
--           Why: one checkout was limited to 1,000 items, but not how many orders wait. Example: a script sends takeaway orders in
--           a loop; Riva's Online orders screen fills up, every staff phone rings for each, and Sara's real order is lost among them.
--           Why the second limit: an order cancelled no longer waits, so sending and cancelling in a loop rang every phone too.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_pending_limit AFTER INSERT ON reservation_order_pending FOR EACH STATEMENT (new rows: new_rows)
--           trg_reservation_order_pending_limit_again AFTER UPDATE ON reservation_order_pending FOR EACH STATEMENT (old_rows,
--           new_rows): only an order the customer sends again (cancelled → pending)
--           Why once per statement: a checkout of 1,000 dishes would count a thousand times while it holds the business lock.
-- TABLES:   reservation_order_pending (read), only the rows' own business and customer
-- LOCKS:    none of its own: every inserter of this table holds the business lock (fn_block_on_lockdown), and so does
--           restore_cancelled_order since 0395, so two orders at the same moment count each other
-- ERRORS:   TOO_MANY_ORDERS

CREATE FUNCTION public.fn_reservation_order_pending_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r record; v_waiting bigint; v_sent bigint;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    -- any other change of a waiting order (answered, expired, a phone erased) sends nothing
    IF NOT EXISTS (SELECT 1 FROM old_rows o JOIN new_rows n ON n.id_business = o.id_business AND n.id = o.id
                    WHERE o.status = 'cancelled' AND n.status = 'pending') THEN
      RETURN NULL;
    END IF;
  END IF;
  FOR r IN SELECT DISTINCT n.id_business, n.id_customer FROM new_rows n
            WHERE n.status = 'pending' AND NOT n.is_gift_wish AND n.order_type <> 'on_site' LOOP
    SELECT COUNT(DISTINCT p.order_group) FILTER (WHERE p.status = 'pending'),
           COUNT(DISTINCT p.order_group) FILTER (WHERE p.created_at > pg_catalog.now() - interval '30 minutes')
      INTO v_waiting, v_sent
      FROM public.reservation_order_pending p
     WHERE p.id_business = r.id_business AND p.id_customer = r.id_customer AND NOT p.is_gift_wish AND p.order_type <> 'on_site';
    IF v_waiting > 3 OR v_sent > 10 THEN
      PERFORM public.fn_raise('TOO_MANY_ORDERS', 'too many orders from this customer here: wait for an answer, or half an hour',
        'reservation_order_pending', NULL);
    END IF;
  END LOOP;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_limit() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_limit() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_limit AFTER INSERT ON public.reservation_order_pending
  REFERENCING NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION public.fn_reservation_order_pending_limit();
CREATE TRIGGER trg_reservation_order_pending_limit_again AFTER UPDATE ON public.reservation_order_pending
  REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
  FOR EACH STATEMENT EXECUTE FUNCTION public.fn_reservation_order_pending_limit();
