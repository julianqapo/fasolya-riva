-- 0309_bill_history_guests
--
-- RUNS ON: cloud
-- WHAT:    list_bill_guests (staff, view_reports) and list_bill_guests_server (a hybrid shop PC, for its tablets), through
--          fn_bill_guests: who joined the business's bills with the app, by nickname only; the bills a nickname joined (the
--          Reservation history's name filter) and the guests of the bills on the screen.
-- WHY:     Owner, 2026-12-13: the history shows who joined each bill and filters by their name; who joined is kept on the
--          cloud only (join_table). On a hybrid shop PC with no internet the page still works without them and says so
--          (owner's choice B). Example: Lana joined table 4 last Friday; typing "lana" finds that bill.
-- SAFE:    New reads; nothing saved changes. Cloud only: join_table is cloud only.
-- MATCHES: sql/rpc/fn_bill_guests.sql, sql/rpc/list_bill_guests.sql, sql/rpc/list_bill_guests_server.sql

-- rpc/fn_bill_guests.sql
CREATE FUNCTION public.fn_bill_guests(p_id_business bigint, p_name text, p_ids bigint[])
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.jsonb_build_object(
    'named', CASE WHEN p_name IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT pg_catalog.jsonb_agg(id_reservation ORDER BY id_reservation DESC) FROM (
        SELECT DISTINCT j.id_reservation FROM public.join_table j JOIN public.customer c ON c.id = j.id_customer
         WHERE j.id_business = p_id_business AND pg_catalog.strpos(pg_catalog.lower(c.nickname), pg_catalog.lower(pg_catalog.btrim(p_name))) > 0
         ORDER BY j.id_reservation DESC LIMIT 5000) x), '[]'::jsonb) END,
    'guests', COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', id_reservation, 'nicknames', nicknames) ORDER BY id_reservation)
        FROM (SELECT j.id_reservation, pg_catalog.jsonb_agg(c.nickname ORDER BY j.id) AS nicknames
                FROM public.join_table j LEFT JOIN public.customer c ON c.id = j.id_customer
               WHERE j.id_business = p_id_business AND j.id_reservation = ANY (COALESCE(p_ids, '{}'))
               GROUP BY j.id_reservation) g), '[]'::jsonb))
$$;
ALTER FUNCTION public.fn_bill_guests(bigint, text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_guests(bigint, text, bigint[]) FROM PUBLIC;

-- rpc/list_bill_guests.sql
CREATE FUNCTION public.list_bill_guests(p_name text, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('view_reports');
  IF (p_name IS NOT NULL AND pg_catalog.char_length(pg_catalog.btrim(p_name)) NOT BETWEEN 1 AND 60) OR COALESCE(pg_catalog.cardinality(p_ids), 0) > 50 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name of 1 to 60 letters, at most 50 bills', NULL, NULL);
  END IF;
  RETURN public.fn_bill_guests(l.o_id_business, p_name, p_ids);
END
$$;
ALTER FUNCTION public.list_bill_guests(text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_guests(text, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_guests(text, bigint[]) TO authenticated;

-- rpc/list_bill_guests_server.sql
CREATE FUNCTION public.list_bill_guests_server(p_name text, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  IF (p_name IS NOT NULL AND pg_catalog.char_length(pg_catalog.btrim(p_name)) NOT BETWEEN 1 AND 60) OR COALESCE(pg_catalog.cardinality(p_ids), 0) > 50 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name of 1 to 60 letters, at most 50 bills', NULL, NULL);
  END IF;
  RETURN public.fn_bill_guests(v_biz, p_name, p_ids);
END
$$;
ALTER FUNCTION public.list_bill_guests_server(text, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_guests_server(text, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_guests_server(text, bigint[]) TO authenticated;

