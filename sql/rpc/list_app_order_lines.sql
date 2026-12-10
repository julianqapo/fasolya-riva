-- list_app_order_lines(p_id_business bigint, p_ids bigint[]) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   Hybrid online orders (sql/RULES.md, Approval order): which app orders are already on a bill of this shop PC.
--            p_ids given: those orders' lines on any bill, for the APPROVAL CHECK (an order the cloud approved whose
--            dishes are not on a bill yet) and for the bill an order's accepted dishes are on. p_ids NULL (every app line
--            on an OPEN bill) is not used since 2026-12-07, when the cloud became the first step. With p_ids, cancelled
--            lines are listed too, with is_deleted (0266): a dish whose line staff cancelled was placed, and the APPROVAL CHECK
--            must never put it back; the bill an order's accepted dishes are on takes only lines not cancelled. Without
--            p_ids they are left out. Split children have no pending id and go with their parent.
-- INPUTS:    the business (the shop PC's own, from its device token); the waiting order ids, or NULL
-- OUTPUT:    [{id_pending, id_line, id_reservation, id_staff, created_at, is_open, is_deleted}], by pending id
-- TABLES:    reservation_order, reservation (read)
-- LOCKS:     none (a read; what the shop PC then writes on the cloud is a compare-and-set, set_pending_order_status)
-- CHECKS:    this business's rows only (BUSINESS ISOLATION RULE)
-- CALLED BY: the local server program (shop-pc/server/src/cloud/orders.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business as an input.
--            SET search_path = ''. Local only: on the cloud, fasolya_local_server is no program of ours (0155), and the
--            cloud's own approval needs no such check (approve_online_order_cloud is one transaction).
-- ERRORS:    none

CREATE FUNCTION public.list_app_order_lines(p_id_business bigint, p_ids bigint[])
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', o.id_reservation_order_pending, 'id_line', o.id,
           'id_reservation', o.id_reservation, 'id_staff', o.id_staff, 'created_at', o.created_at, 'is_open', NOT r.is_discharged,
           'is_deleted', o.is_deleted)
           ORDER BY o.id_reservation_order_pending), '[]'::jsonb)
    FROM public.reservation_order o
    JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = p_id_business AND o.id_reservation_order_pending IS NOT NULL
     AND CASE WHEN p_ids IS NULL THEN NOT r.is_discharged AND NOT o.is_deleted ELSE o.id_reservation_order_pending = ANY (p_ids) END
$$;
ALTER FUNCTION public.list_app_order_lines(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_app_order_lines(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_app_order_lines(bigint, bigint[]) TO fasolya_local_server;
