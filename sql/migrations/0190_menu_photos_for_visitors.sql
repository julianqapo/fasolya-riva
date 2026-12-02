-- 0190_menu_photos_for_visitors
--
-- RUNS ON: cloud
-- WHAT:    A visitor who is not signed in (anon) may read the dish photos the place's menu shows, and only those: the new
--          helper fn_menu_photo(name) and the storage read policy products_read_menu on the bucket 'products'. Signed-in
--          logins keep reading through products_read as before. Runs the policy only where Supabase Storage exists.
-- WHY:     The menu itself opens before signing in (get_menu, 0119), but its photos did not: a visitor who scanned the
--          table's QR code saw grey letter tiles instead of food (owner, 2026-12-01). Example: Lana scans Riva's QR code
--          and sees the burger's photo before she signs in to order.
-- SAFE:    The visitor reads only files whose photo row is uploaded, on an active dish of a section and business that are
--          open: exactly what get_menu already lists for them. Removed dishes, closed places and files with no row stay
--          unreadable; nothing can be written, and the bucket stays private (no public address).
-- MATCHES: sql/rpc/fn_menu_photo.sql; sql/RULES.md IMAGE SYNC RULE (storage policy)

-- sql/rpc/fn_menu_photo.sql
CREATE FUNCTION public.fn_menu_photo(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN p_name ~ '^[0-9]{1,18}/products/[0-9]{1,18}/[0-9]{1,18}\.webp$' THEN EXISTS (
    SELECT 1 FROM public.product_img i
      JOIN public.product p ON p.id_business = i.id_business AND p.id = i.id_product AND p.is_active AND NOT p.is_deleted
      JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
      JOIN public.business b ON b.id = i.id_business AND b.closed_at IS NULL
     WHERE i.id_business = pg_catalog.split_part(p_name, '/', 1)::bigint
       AND i.id_product = pg_catalog.split_part(p_name, '/', 3)::bigint
       AND i.cloud_path = p_name AND i.is_uploaded)
  ELSE false END
$$;
ALTER FUNCTION public.fn_menu_photo(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_menu_photo(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_menu_photo(text) TO anon;

DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE $p$CREATE POLICY products_read_menu ON storage.objects FOR SELECT TO anon
      USING (bucket_id = 'products' AND public.fn_menu_photo(name))$p$;
  END IF;
END
$$;
