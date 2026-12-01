-- 0180_photos_on_the_shop_pc
--
-- RUNS ON: local
-- WHAT:    The shop PC keeps a hybrid business's product photos and sends them to the cloud (IMAGE SYNC RULE):
--          list_product_images (the photo worker's list), check_photo_upload (may this tablet's login put this photo's file
--          on the PC), mark_product_image_sent (the cloud took the file) and mark_product_image_lost (the file is nowhere:
--          IMAGE_LOST).
-- WHY:     A hybrid business could not add a photo at all: the tablet's upload went to the shop PC, which had no place for
--          it, and nothing sent a photo to the cloud. Example: Riva adds the burger's photo on the shop's tablet; it shows at
--          once on every tablet, even without internet, and reaches the customers' app when the PC has sent it.
-- MATCHES: sql/rpc/list_product_images.sql, sql/rpc/check_photo_upload.sql, sql/rpc/mark_product_image_sent.sql,
--          sql/rpc/mark_product_image_lost.sql; sql/RULES.md IMAGE SYNC RULE
CREATE FUNCTION public.list_product_images(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', i.id, 'id_product', i.id_product, 'cloud_path', i.cloud_path,
    'local_path', i.local_path, 'is_uploaded', i.is_uploaded,
    'queued', EXISTS (SELECT 1 FROM public.sync_queue q WHERE q.id_business = i.id_business AND q.table_name = 'product_img'
                        AND q.record_id = i.id AND q.status <> 'completed')) ORDER BY i.id), '[]'::jsonb)
    FROM public.product_img i
   WHERE i.id_business = p_id_business
$$;
ALTER FUNCTION public.list_product_images(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_product_images(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_product_images(bigint) TO fasolya_local_server;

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

CREATE FUNCTION public.mark_product_image_sent(p_id_business bigint, p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  UPDATE public.product_img SET is_uploaded = true
   WHERE id_business = p_id_business AND id = p_id_product_img AND local_path IS NOT NULL AND NOT is_uploaded;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n = 1);
END
$$;
ALTER FUNCTION public.mark_product_image_sent(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_product_image_sent(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_product_image_sent(bigint, bigint) TO fasolya_local_server;

CREATE FUNCTION public.mark_product_image_lost(p_id_business bigint, p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_product bigint;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  UPDATE public.product_img SET local_path = NULL
   WHERE id_business = p_id_business AND id = p_id_product_img AND local_path IS NOT NULL AND NOT is_uploaded
  RETURNING id_product INTO v_product;
  IF v_product IS NULL THEN RETURN pg_catalog.jsonb_build_object('marked', false); END IF;
  PERFORM public.log_system_error(p_id_business, 'sync', 'IMAGE_LOST', 'a photo''s file is on no disk and never reached the cloud',
    pg_catalog.jsonb_build_object('id_product', v_product, 'id_product_img', p_id_product_img), 'warning', 'product_img', p_id_product_img);
  RETURN pg_catalog.jsonb_build_object('marked', true);
END
$$;
ALTER FUNCTION public.mark_product_image_lost(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_product_image_lost(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_product_image_lost(bigint, bigint) TO fasolya_local_server;
