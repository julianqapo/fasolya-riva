-- add_product_image(p_id_product bigint, p_is_main boolean DEFAULT false) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Adds a photo row and builds its storage path itself (PHOTO PATH RULE): {id_business}/products/{id_product}/{id}.webp,
--            and on the local server also local_path. The app uploads the file there; it never sends a path. At most 3
--            photos per product (by trigger). A main photo replaces the previous main one.
-- INPUTS:    the product; whether it is the main photo
-- OUTPUT:    {"id": the photo, "cloud_path": where to upload it}
-- TABLES:    product (read), product_img (insert, update), log
-- LOCKS:     business lock and staff row; the product FOR UPDATE (by the image cap trigger)
-- CHECKS:    permission 'manage_menu'; product in this business (NOT_FOUND); MAX_IMAGES (by trigger)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, MAX_IMAGES

CREATE FUNCTION public.add_product_image(p_id_product bigint, p_is_main boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_path text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'product not found', 'product', p_id_product); END IF;
  v_id := pg_catalog.nextval(pg_catalog.pg_get_serial_sequence('public.product_img', 'id'));
  v_path := l.o_id_business || '/products/' || p_id_product || '/' || v_id || '.webp';
  IF COALESCE(p_is_main, false) THEN
    UPDATE public.product_img SET is_main = false WHERE id_business = l.o_id_business AND id_product = p_id_product AND is_main;
  END IF;
  INSERT INTO public.product_img (id, id_business, id_product, local_path, cloud_path, is_uploaded, is_main)
  VALUES (v_id, l.o_id_business, p_id_product,
          CASE WHEN pg_catalog.current_setting('app.origin', true) = 'local' THEN 'products/' || p_id_product || '/' || v_id || '.webp' END,
          v_path, false, COALESCE(p_is_main, false));
  PERFORM public.fn_log(l.o_id_business, 'product_img', v_id, 'insert', pg_catalog.jsonb_build_object('id_product', p_id_product), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id, 'cloud_path', v_path);
END
$$;
ALTER FUNCTION public.add_product_image(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_product_image(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_product_image(bigint, boolean) TO authenticated;
