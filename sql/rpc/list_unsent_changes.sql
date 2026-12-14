-- list_unsent_changes() RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   UNSENT CHANGES screen: on a shop PC that was switched off (business_sync.is_replaced: a newer PC was approved,
--            or GO BACK TO CLOUD), what people did here that never reached the cloud, so staff enter each one again on the
--            cloud address: the Log rows still waiting in sync_queue ('pending' or 'in_progress'), every action writes one,
--            with the staff member and the time; each Log row once, even when the move back to the cloud queued it again
--            (sync_barrier_requeue; 0332, before it showed twice). A bill's lines, payments, discounts and the bill itself are grouped on one
--            card (with its table number, kind and opening time); every other action is a card of its own; oldest first.
--            Each entry carries its dish's name (an order line) and the currency of its money, so the screen says
--            "2 × Shawarma" and "11,500 IQD", never a row number. Totals, stock counts and summaries are left out: the
--            cloud works them out again when the actions are entered.
-- INPUTS:    none (the business and the staff member from the login)
-- OUTPUT:    {"total": entries, "cards": [{"id_reservation": n | null, "place": table number | null, "order_type", "opened_at",
--            "entries": [{"id", "table_name", "record_id", "action", "details", "id_staff", "username", "is_owner",
--            "created_at", "product": names | null, "currency": {"code"}}]}]} (no decimals since 0244)
-- TABLES:    sync_queue, log, staff, business_sync, reservation, reservation_order, reservation_transaction,
--            reservation_discount, place, product, currency (read)
-- LOCKS:     none: a read, on a PC that takes no write any more
-- CHECKS:    a staff login of this business, active, its token not stale (NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN: as
--            fn_staff_login, which cannot be used here, since it refuses every call on a switched-off PC); only on a
--            switched-off PC (INVALID_VALUE: elsewhere the changes are still being sent); the LOG READ RULE: the owner and
--            staff with view_reports see everyone's, others only their own
-- CALLED BY: the staff app on a switched-off shop PC (apps/staff/app/shop-pc-unsent.tsx)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE). Reads only.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_unsent_changes()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_biz bigint; v_staff bigint; s record; v_all boolean; v_out jsonb;
BEGIN
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  v_staff := NULLIF(v_claims ->> 'id_staff', '')::bigint;
  IF v_biz IS NULL OR v_staff IS NULL THEN PERFORM public.fn_raise('NO_PERMISSION', 'not a staff login', NULL, NULL); END IF;
  SELECT is_admin, is_active, is_deleted, login_valid_from INTO s FROM public.staff WHERE id_business = v_biz AND id = v_staff;
  IF NOT FOUND OR NOT s.is_active OR s.is_deleted THEN
    PERFORM public.fn_raise('STAFF_INACTIVE', pg_catalog.format('staff %s.%s is not active', v_biz, v_staff), 'staff', v_staff);
  END IF;
  IF public.fn_staff_token_stale(s.login_valid_from) THEN
    PERFORM public.fn_raise('LOGIN_AGAIN', 'your login changed or expired: log in again', 'staff', v_staff);
  END IF;
  IF NOT COALESCE((SELECT is_replaced FROM public.business_sync WHERE id_business = v_biz), false) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'only on a switched-off shop PC: here the changes are still being sent', 'business_sync', v_biz);
  END IF;
  v_all := s.is_admin OR public.fn_has_permission(v_biz, v_staff, 'view_reports');   -- LOG READ RULE

  WITH e AS (
    SELECT g.id, g.table_name, g.record_id, g.action, g.details, g.id_staff, st.username, COALESCE(st.is_admin, false) AS is_owner, g.created_at,
           CASE g.table_name
             WHEN 'reservation' THEN g.record_id
             WHEN 'reservation_order' THEN (SELECT x.id_reservation FROM public.reservation_order x WHERE x.id_business = v_biz AND x.id = g.record_id)
             WHEN 'reservation_transaction' THEN (SELECT x.id_reservation FROM public.reservation_transaction x WHERE x.id_business = v_biz AND x.id = g.record_id)
             WHEN 'reservation_discount' THEN (SELECT x.id_reservation FROM public.reservation_discount x WHERE x.id_business = v_biz AND x.id = g.record_id)
           END AS bill,
           CASE WHEN g.table_name = 'reservation_order' THEN (SELECT p.name FROM public.reservation_order x JOIN public.product p
                  ON p.id_business = x.id_business AND p.id = x.id_product WHERE x.id_business = v_biz AND x.id = g.record_id) END AS product,
           (SELECT pg_catalog.jsonb_build_object('code', c.code) FROM public.currency c
             WHERE c.id_business = v_biz AND (c.id = NULLIF(g.details ->> 'id_currency', '')::bigint
                                              OR (g.details ->> 'id_currency' IS NULL AND c.is_base)) LIMIT 1) AS currency
      FROM public.log g
      LEFT JOIN public.staff st ON st.id_business = g.id_business AND st.id = g.id_staff
     WHERE g.id_business = v_biz
       -- each Log row once, even when it waits in the queue twice (sync_barrier_requeue queued it again: 0332)
       AND EXISTS (SELECT 1 FROM public.sync_queue q WHERE q.id_business = v_biz AND q.table_name = 'log'
                    AND q.record_id = g.id AND q.status <> 'completed')
       AND (v_all OR g.id_staff = v_staff)
  ), c AS (   -- one card per bill, one per other action (its own Log id)
    SELECT COALESCE('b' || e.bill, 'g' || e.id) AS card, e.bill, pg_catalog.min(e.created_at) AS first_at,
           pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'table_name', e.table_name, 'record_id', e.record_id,
             'action', e.action, 'details', e.details, 'id_staff', e.id_staff, 'username', e.username, 'is_owner', e.is_owner,
             'created_at', e.created_at, 'product', e.product, 'currency', e.currency) ORDER BY e.created_at, e.id) AS entries
      FROM e GROUP BY 1, 2
  )
  SELECT pg_catalog.jsonb_build_object('total', (SELECT pg_catalog.count(*) FROM e),
    'cards', COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', c.bill, 'place', pl.number, 'order_type', r.order_type,
      'opened_at', r.created_at, 'entries', c.entries) ORDER BY c.first_at, c.card), '[]'::jsonb))
    INTO v_out
    FROM c
    LEFT JOIN public.reservation r ON r.id_business = v_biz AND r.id = c.bill
    LEFT JOIN public.place pl ON pl.id_business = v_biz AND pl.id = r.id_place;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_unsent_changes() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_unsent_changes() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_unsent_changes() TO authenticated;
