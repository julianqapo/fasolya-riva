-- expire_waiting_orders() RETURNS integer
--
-- RUNS ON:   cloud only
-- PURPOSE:   WAITING ORDER TIMEOUT RULE: an app order (reservation_order_pending, not a gift wish) that staff have not answered
--            30 minutes after the customer sent it is set 'expired', so it leaves the staff's waiting list and the customer is
--            told (the row is live through Realtime). One business at a time.
-- INPUTS:    none
-- OUTPUT:    how many rows expired
-- TABLES:    reservation_order_pending (update)
-- LOCKS:     each row by a compare-and-set UPDATE ... WHERE status = 'pending', so an approval that locked the row first wins
--            and the expiry then skips it
-- CHECKS:    still 'pending', not a gift wish (a wish waits until its bill closes, GIFT WISH RULE), sent over 30 minutes ago
-- CALLED BY: pg_cron every minute, as the database owner (0045)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.expire_waiting_orders()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE b bigint; v_n integer; v_all integer := 0;
BEGIN
  FOR b IN SELECT DISTINCT id_business FROM public.reservation_order_pending
            WHERE status = 'pending' AND NOT is_gift_wish AND created_at < pg_catalog.now() - interval '30 minutes' ORDER BY 1 LOOP
    UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
     WHERE id_business = b AND status = 'pending' AND NOT is_gift_wish AND created_at < pg_catalog.now() - interval '30 minutes';
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_all := v_all + v_n;
  END LOOP;
  RETURN v_all;
END
$$;
ALTER FUNCTION public.expire_waiting_orders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.expire_waiting_orders() FROM PUBLIC;
