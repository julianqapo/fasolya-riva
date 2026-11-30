-- 0158_list_app_order_lines
--
-- RUNS ON: local
-- WHAT:    New function list_app_order_lines: the app orders already on a bill of this shop PC, for the shop PC's own
--          program only.
-- WHY:     Hybrid online orders (sql/RULES.md, Approval order): the shop PC must know which waiting orders it already put
--          on a bill, for the APPROVAL CHECK after a reconnect (step 2 never reached the cloud) and before a reject
--          ("already approved, it is on bill #…"). Its role reads no table itself, so it had no way to know.
--          Example: Sara's pizza is approved at 20:01 as the internet drops; at 20:05 the internet is back, and without
--          this the cloud still says "waiting", Sara can still cancel, and the driver takes a pizza nobody wants.
-- MATCHES: sql/rpc/list_app_order_lines.sql; sql/RULES.md (Approval order, APPROVAL CHECK, On reject)
CREATE FUNCTION public.list_app_order_lines(p_id_business bigint, p_ids bigint[])
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', o.id_reservation_order_pending, 'id_line', o.id,
           'id_reservation', o.id_reservation, 'id_staff', o.id_staff, 'created_at', o.created_at, 'is_open', NOT r.is_discharged)
           ORDER BY o.id_reservation_order_pending), '[]'::jsonb)
    FROM public.reservation_order o
    JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
   WHERE o.id_business = p_id_business AND o.id_reservation_order_pending IS NOT NULL AND NOT o.is_deleted
     AND CASE WHEN p_ids IS NULL THEN NOT r.is_discharged ELSE o.id_reservation_order_pending = ANY (p_ids) END
$$;
ALTER FUNCTION public.list_app_order_lines(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_app_order_lines(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_app_order_lines(bigint, bigint[]) TO fasolya_local_server;
