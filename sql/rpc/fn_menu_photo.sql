-- fn_menu_photo(p_name text) RETURNS boolean
--
-- RUNS ON:   cloud only (the storage bucket 'products' exists only on Supabase)
-- PURPOSE:   For the storage read policy products_read_menu: true only when the file is a photo the place's menu shows to
--            anyone (get_menu): its product_img row is uploaded, its product is active and not deleted, in a section that
--            is not deleted, of a business that is not closed. So a visitor who is not signed in (anon) sees the dish
--            photos of the menu they opened from a QR code or a shared link, and nothing else in the bucket: not the
--            photo of a dish taken off the menu, not a closed place's, not a file no row points to (0190).
--            Why: before, only signed-in people could read photos, so a visitor who scanned the table's QR code saw grey
--            letter tiles instead of food (owner, 2026-12-01). Example: Lana scans Riva's QR code before signing in and
--            sees the burger's photo; the photo of the soup Riva removed last week still answers "not found".
--            Since 0224 the bucket is public to read (owner, 2026-12-05), so the apps show every photo at its public address
--            and no longer ask for signed links; this policy only still serves an app on the version before, which does.
-- INPUTS:    p_name  the object's path in the bucket: {id_business}/products/{id_product}/{id}.webp (PHOTO PATH RULE).
--            Anything else answers false.
-- OUTPUT:    true when the menu shows this photo, else false
-- TABLES:    product_img, product, menu, business (read)
-- LOCKS:     none (a read helper; the policy compares it)
-- CHECKS:    the path's shape first, so a path that is not a photo's never reaches the number casts
-- CALLED BY: the storage read policy products_read_menu (0190), as the visitor reading the file
-- ACCESS:    granted to visitors (anon): a policy runs it as the reader. SECURITY DEFINER, SET search_path = ''; it answers
--            only true or false about one path, never a row.
-- ERRORS:    none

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
