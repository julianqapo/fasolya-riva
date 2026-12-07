-- list_removed_app_order_lines(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   Hybrid APPROVAL CHECK: app lines already taken off an OPEN bill because the cloud row was cancelled,
--            rejected or expired. The Online orders page reads these, asks the cloud, and shows the message while
--            that cloud row is still cancelled, rejected or expired. When the customer sends a cancelled order back
--            to waiting, or staff accept it again, the message goes.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    [{id_pending, id_line, id_reservation, is_wasted}], by pending id
-- TABLES:    reservation_order, reservation (read)
-- LOCKS:     none (a read)
-- CHECKS:    this business's rows only (BUSINESS ISOLATION RULE)
-- CALLED BY: nothing since 2026-12-07 (owner): an app dish goes on a bill only once the cloud approved it, and an approved
--            order never changes on the cloud, so no line is taken off because of the cloud any more (sql/RULES.md,
--            Approval order). Kept because the schema only grows (CLAUDE.md section 2, Database rules 1).
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business as an input.
--            SET search_path = ''. Local only.
-- ERRORS:    none

CREATE FUNCTION public.list_removed_app_order_lines(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', o.id_reservation_order_pending, 'id_line', o.id,
           'id_reservation', o.id_reservation, 'is_wasted', o.is_wasted) ORDER BY o.id_reservation_order_pending), '[]'::jsonb)
    FROM public.reservation_order o
    JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = p_id_business AND o.id_reservation_order_pending IS NOT NULL AND o.is_deleted
     AND o.parent_order_id IS NULL AND NOT r.is_discharged
$$;
ALTER FUNCTION public.list_removed_app_order_lines(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_removed_app_order_lines(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_removed_app_order_lines(bigint) TO fasolya_local_server;
