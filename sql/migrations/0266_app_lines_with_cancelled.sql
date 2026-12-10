-- 0266_app_lines_with_cancelled
--
-- RUNS ON: local
-- WHAT:    list_app_order_lines, given the dishes' ids, lists their cancelled lines too, with is_deleted.
-- WHY:     The shop PC's APPROVAL CHECK reads it to find the dishes the cloud approved that have no line here: a dish staff
--          cancelled has one, so it is never put back on the bill (0265). Example: staff take Sara's burger off table 4's
--          bill; the check no longer sees it as missing.
-- SAFE:    Only the function changes, same inputs; one more field in each row. Without ids, the same rows as before.
-- MATCHES: sql/rpc/list_app_order_lines.sql
-- rpc/list_app_order_lines.sql
CREATE OR REPLACE FUNCTION public.list_app_order_lines(p_id_business bigint, p_ids bigint[])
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
