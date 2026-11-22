-- mark_product_image_uploaded(p_id_product_img bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Cloud mode: after the app uploaded a photo to the path the database built, marks it uploaded, only if the file
--            really is in the storage bucket (PHOTO PATH RULE). Until then the menu shows a placeholder.
-- INPUTS:    the photo
-- OUTPUT:    {"id": the photo}
-- TABLES:    product_img (update), storage.objects (read)
-- LOCKS:     business lock and staff row; the photo row (one UPDATE)
-- CHECKS:    permission 'manage_menu'; photo in this business (NOT_FOUND); the file exists (NOT_FOUND)
-- CALLED BY: menu page (cloud mode)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.mark_product_image_uploaded(p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  SELECT cloud_path INTO v_old FROM (SELECT pg_catalog.to_jsonb(i.cloud_path) AS cloud_path FROM public.product_img i
    WHERE i.id_business = l.o_id_business AND i.id = p_id_product_img) s;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'photo not found', 'product_img', p_id_product_img); END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'products' AND o.name = v_old #>> '{}') THEN
    PERFORM public.fn_raise('NOT_FOUND', 'the file was not uploaded', 'product_img', p_id_product_img);
  END IF;
  UPDATE public.product_img SET is_uploaded = true WHERE id_business = l.o_id_business AND id = p_id_product_img;
  RETURN pg_catalog.jsonb_build_object('id', p_id_product_img);
END
$$;
ALTER FUNCTION public.mark_product_image_uploaded(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_product_image_uploaded(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_product_image_uploaded(bigint) TO authenticated;
