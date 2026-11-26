-- 0119_business_search_favourites
--
-- RUNS ON: cloud
-- WHAT:    BUSINESS DIRECTORY RULE, parts 2-4:
--          - search_businesses: signed-in customers find every open business of every type by name, type, city and
--            "near me" (the phone's point, never saved); pinned businesses first; closed ones never; unpaid ones marked;
--          - table customer_favourite_business, with add_favourite_business / remove_favourite_business (hard delete, on
--            the SOFT-DELETE RULE's list); delete_customer_account deletes a customer's pins;
--          - look before signing in: get_business and get_menu are granted to visitors who are not signed in (anon), so a
--            QR code or a shared link shows the business and its menu at once; anon gets USAGE on the schema and EXECUTE
--            on these two functions only (no table, no other function).
-- WHY:     Owner's decisions, 2026-11-25. Example: Sara scans the QR on table 5 at Riva's and sees the menu without an
--          account; she signs in only to order. Later she opens the app at home, Riva's is first in her list because she
--          pinned it, and "near me" shows a new café 1.2 km away.
-- MATCHES: sql/tables/customer_favourite_business.sql, sql/rpc/search_businesses.sql, sql/rpc/add_favourite_business.sql,
--          sql/rpc/remove_favourite_business.sql, sql/rpc/delete_customer_account.sql, sql/rpc/get_business.sql,
--          sql/rpc/get_menu.sql; sql/RULES.md BUSINESS DIRECTORY RULE, SOFT-DELETE RULE, CUSTOMER ACCOUNT DELETION RULE,
--          RPC ONLY RULE (anon)

-- Supabase's role for visitors who are not signed in; it exists on every Supabase project (made here only for a cloud
-- database built outside Supabase, e.g. the tests)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF;
END $$;
GRANT USAGE ON SCHEMA public TO anon;

CREATE TABLE public.customer_favourite_business (
  id_customer uuid        NOT NULL,
  id_business bigint      NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_favourite_business_pkey PRIMARY KEY (id_customer, id_business),
  CONSTRAINT customer_favourite_business_customer_fkey FOREIGN KEY (id_customer) REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_favourite_business_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT
);
ALTER TABLE public.customer_favourite_business ENABLE ROW LEVEL SECURITY;
GRANT DELETE ON public.customer_favourite_business TO fasolya_api;

CREATE FUNCTION public.add_favourite_business(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_closed timestamptz;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  SELECT closed_at INTO v_closed FROM public.business WHERE id = p_id_business FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business); END IF;
  IF v_closed IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;
  INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (v_me, p_id_business)
  ON CONFLICT (id_customer, id_business) DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('is_favourite', true);
END
$$;
ALTER FUNCTION public.add_favourite_business(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_favourite_business(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_favourite_business(bigint) TO authenticated;

CREATE FUNCTION public.remove_favourite_business(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_favourite_business WHERE id_customer = v_me AND id_business = p_id_business;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s is not pinned', p_id_business), 'business', p_id_business);
  END IF;
  RETURN pg_catalog.jsonb_build_object('is_favourite', false);
END
$$;
ALTER FUNCTION public.remove_favourite_business(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_favourite_business(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_favourite_business(bigint) TO authenticated;

CREATE FUNCTION public.search_businesses(p_text text, p_type text, p_id_city bigint, p_latitude numeric, p_longitude numeric,
  p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_type bigint; v_pat text; v_rows jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.char_length(COALESCE(p_text, '')) > 100 OR COALESCE(p_offset, 0) NOT BETWEEN 0 AND 10000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a search has at most 100 characters; the page offset is 0 to 10,000', NULL, NULL);
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a map point needs both parts, on the globe', NULL, NULL);
  END IF;
  IF NULLIF(p_type, '') IS NOT NULL THEN
    SELECT id INTO v_type FROM public.business_type WHERE name = p_type;
    IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('unknown business type %s', p_type), NULL, NULL); END IF;
  END IF;
  IF p_id_city IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.city WHERE id = p_id_city) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('city %s is not on the list', p_id_city), 'city', p_id_city);
  END IF;
  -- the typed text matches anywhere in the name; % and _ in it are plain characters, not wildcards
  -- shortcut: no Arabic letter folding (أ/إ/ا, ة/ه, ى/ي) and no index (a plain scan of open businesses); add both when
  -- customers report misses or the business count makes search slow
  IF pg_catalog.btrim(COALESCE(p_text, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_text), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH found AS (
    SELECT b.id, b.organization_slug, b.name, t.name AS type,
           COALESCE(b.subscribed_until > pg_catalog.now(), false) AS takes_orders,
           f.id_business IS NOT NULL AS is_favourite,
           CASE WHEN p_latitude IS NOT NULL THEN pg_catalog.round((6371 * 2 * pg_catalog.asin(pg_catalog.sqrt(
               pg_catalog.power(pg_catalog.sin(pg_catalog.radians((l.latitude - p_latitude)::float8) / 2), 2)
             + pg_catalog.cos(pg_catalog.radians(p_latitude::float8)) * pg_catalog.cos(pg_catalog.radians(l.latitude::float8))
             * pg_catalog.power(pg_catalog.sin(pg_catalog.radians((l.longitude - p_longitude)::float8) / 2), 2))))::numeric, 1)
           END AS distance_km   -- the great-circle distance (haversine), in km
      FROM public.business b
      JOIN public.business_type t ON t.id = b.id_business_type
      LEFT JOIN public.business_location l ON l.id_business = b.id
      LEFT JOIN public.customer_favourite_business f ON f.id_customer = v_me AND f.id_business = b.id
     WHERE b.closed_at IS NULL
       AND (v_pat IS NULL OR b.name ILIKE v_pat OR b.organization_slug ILIKE v_pat)
       AND (v_type IS NULL OR b.id_business_type = v_type)
       AND (p_id_city IS NULL OR l.id_city = p_id_city)
       AND (p_latitude IS NULL OR l.latitude IS NOT NULL)
  ), ranked AS (
    SELECT found.*, pg_catalog.row_number() OVER (ORDER BY is_favourite DESC, distance_km NULLS LAST, name, id) AS n FROM found
  ), page AS (   -- one result more than a page, to know whether another page follows
    SELECT * FROM ranked WHERE n > COALESCE(p_offset, 0) AND n <= COALESCE(p_offset, 0) + 31
  )
  SELECT pg_catalog.jsonb_build_object(
           'results', COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'slug', organization_slug, 'name', name,
                        'type', type, 'takes_orders', takes_orders, 'is_favourite', is_favourite, 'distance_km', distance_km,
                        'location', public.fn_business_location_json(id)) ORDER BY n)
                        FILTER (WHERE n <= COALESCE(p_offset, 0) + 30), '[]'::jsonb),
           'has_more', pg_catalog.count(*) > 30)
    INTO v_rows FROM page;
  RETURN v_rows;
END
$$;
ALTER FUNCTION public.search_businesses(text, text, bigint, numeric, numeric, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.search_businesses(text, text, bigint, numeric, numeric, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_businesses(text, text, bigint, numeric, numeric, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in may look at a business by its link; any signed-in
  -- login must be a customer (a POS staff login or the shop PC is still refused)
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'anon' THEN v_me := public.fn_customer_login(); END IF;

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false),
                                            'location', public.fn_business_location_json(b.id))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated, anon;

CREATE OR REPLACE FUNCTION public.get_menu(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in may look at a business by its link; any signed-in
  -- login must be a customer (a POS staff login or the shop PC is still refused)
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'anon' THEN v_me := public.fn_customer_login(); END IF;
  -- CLOSED BUSINESS RULE (0085): the link of a closed business shows "This business is closed", never its menu
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business AND closed_at IS NOT NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_menu', p.id_menu, 'section', m.name, 'name', p.name,
           'unit', p.unit, 'price', pp.price, 'available', p.is_prepared OR p.item_left > 0,
           'photos', (SELECT COALESCE(pg_catalog.jsonb_agg(i.cloud_path ORDER BY i.is_main DESC, i.id), '[]'::jsonb) FROM public.product_img i
                       WHERE i.id_business = p.id_business AND i.id_product = p.id AND i.is_uploaded)) ORDER BY m.id, p.id)
    FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
    JOIN public.product_price pp ON pp.id_business = p.id_business AND pp.id_product = p.id
   WHERE p.id_business = p_id_business AND p.is_active AND NOT p.is_deleted), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.get_menu(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_menu(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_menu(bigint) TO authenticated, anon;

CREATE OR REPLACE FUNCTION public.delete_customer_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  -- FINISHED ORDER (0102): its step is finished AND its bill is closed. Why: staff mark a delivery delivered before the
  -- cashier closes the bill; deleting in between erased the phone and address of a customer who still owed it.
  IF EXISTS (SELECT 1 FROM public.customer_order_tracking t WHERE t.id_customer = v_me
               AND (t.status IS NULL OR t.status NOT IN ('delivered', 'picked_up', 'cancelled')
                    OR EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation
                                 AND NOT r.is_discharged))) THEN
    PERFORM public.fn_raise('ORDER_ACTIVE', 'You have an order in progress. You can delete your account once it is finished.', NULL, NULL);
  END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NULL;
  -- a wish someone already gifted expires too: a deleted account receives nothing, and the gifter is not charged
  UPDATE public.reservation_order_pending SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL,
         updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL;
  -- GIFT WISH RULE (0108): a gift they made, not on a bill yet, goes back to open. One already on a bill (approved on the
  -- shop PC, the cloud not told yet) keeps its gifter, as in fn_discharge_join_row (0103): cleared, someone else could gift
  -- it again while the gifter's table pays for it.
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_customer_gifter = v_me AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id);
  UPDATE public.reservation_order_pending SET delivery_phone = '[erased]', delivery_address = '[erased]'
   WHERE id_customer = v_me AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL);
  DELETE FROM public.customer_contact WHERE id_customer = v_me;
  DELETE FROM public.customer_location WHERE id_customer = v_me;
  DELETE FROM public.customer_favourite_business WHERE id_customer = v_me;   -- BUSINESS DIRECTORY RULE (0119)
  DELETE FROM public.customer_block WHERE v_me IN (id_customer_blocker, id_customer_blocked);
  DELETE FROM public.customer_push_subscription WHERE id_customer = v_me;
  UPDATE public.customer SET name = NULL, email = NULL, nickname = NULL, theme_id = NULL, is_deleted = true, deleted_at = pg_catalog.now()
   WHERE id = v_me;
  -- ONE LOGIN TWO APPS RULE (0080): the same login may own a business (business.email is kept in lowercase); keep it then
  RETURN pg_catalog.jsonb_build_object('deleted', true, 'delete_login', NOT EXISTS (
    SELECT 1 FROM public.business WHERE email = pg_catalog.lower(auth.jwt() ->> 'email')));
END
$$;
ALTER FUNCTION public.delete_customer_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_customer_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_account() TO authenticated;

