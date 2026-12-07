-- delete_product_image(p_id_product_img bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Deletes a photo row (hard delete on the SOFT-DELETE RULE's list) and returns its paths, so the app or the
--            local worker deletes exactly this business's file.
-- INPUTS:    the photo
-- OUTPUT:    {"cloud_path", "local_path"} of the deleted file
-- TABLES:    product_img (delete), log
-- LOCKS:     business lock and staff row; the row is removed in one statement (DELETE … RETURNING)
-- CHECKS:    permission 'manage_menu'; photo in this business (NOT_FOUND)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.delete_product_image(p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_path text; v_local text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  DELETE FROM public.product_img WHERE id_business = l.o_id_business AND id = p_id_product_img RETURNING cloud_path, local_path INTO v_path, v_local;
  IF v_path IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'photo not found', 'product_img', p_id_product_img); END IF;
  PERFORM public.fn_log(l.o_id_business, 'product_img', p_id_product_img, 'delete', pg_catalog.jsonb_build_object('cloud_path', v_path), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cloud_path', v_path, 'local_path', v_local);
END
$$;
ALTER FUNCTION public.delete_product_image(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_product_image(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_product_image(bigint) TO authenticated;
