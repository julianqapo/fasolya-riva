-- check_photo_upload(p_id_product_img bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   IMAGE SYNC RULE, hybrid: before the shop PC keeps a photo a tablet sends it (or answers that it arrived), it asks
--            with that tablet's own login whether this person may put a file there: the same staff who may add a photo
--            (manage_menu or the owner), for a photo row of their own business that add_product_image made on this PC and
--            whose file has not gone to the cloud yet. The PC then writes the file only at the path the database built.
--            Why: the PC's disk is written by the PC program, not the database, so without this check any login could
--            replace the burger photo, or put a file under another business's name.
-- INPUTS:    the photo
-- OUTPUT:    {"id", "cloud_path", "local_path"}
-- TABLES:    product_img (read)
-- LOCKS:     none: a read (the file is written after it; a row removed meanwhile leaves a file the photo worker removes)
-- CHECKS:    permission 'manage_menu'; the photo in this business, made on this PC (local_path) and not yet sent (NOT_FOUND)
-- CALLED BY: the local server (shop-pc/server/src/cloud/photos.ts), with the tablet's login (a tablet may also call it: it only reads)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE). Reads only.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.check_photo_upload(p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  SELECT pg_catalog.jsonb_build_object('id', i.id, 'cloud_path', i.cloud_path, 'local_path', i.local_path) INTO v
    FROM public.product_img i
   WHERE i.id_business = l.o_id_business AND i.id = p_id_product_img AND i.local_path IS NOT NULL AND NOT i.is_uploaded;
  IF v IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'no photo waiting for its file', 'product_img', p_id_product_img); END IF;
  RETURN v;
END
$$;
ALTER FUNCTION public.check_photo_upload(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.check_photo_upload(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_photo_upload(bigint) TO authenticated;
