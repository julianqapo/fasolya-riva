-- mark_product_image_lost(p_id_business bigint, p_id_product_img bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   IMAGE SYNC RULE, LOCAL START RULE step 4: a photo row whose file is nowhere (not on this PC for 10 minutes, and
--            never sent to the cloud: an old PC's disk, or a tablet that lost the connection after Save) is marked lost:
--            local_path NULL, so the upload worker stops trying, the move back to the cloud does not wait for it, and the
--            Menu page shows "photo lost" with Remove. One IMAGE_LOST row for the developer (system_error_log).
--            Why: otherwise the worker would try forever to send a file that does not exist, and the move back to the
--            cloud would wait for it forever (SYNC BARRIER step 2).
-- INPUTS:    the business (the shop PC's own); the photo
-- OUTPUT:    {"marked": true} or {"marked": false} (removed, sent or already lost meanwhile)
-- TABLES:    product_img (update), system_error_log (insert, through log_system_error)
-- LOCKS:     the business lock (fn_block_on_lockdown); the photo row (one compare-and-set UPDATE)
-- CHECKS:    a photo of this business that has a local path and was never sent
-- CALLED BY: the local server's photo worker (shop-pc/server/src/cloud/photos.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
--            No Log row: nobody did it; the developer's IMAGE_LOST row says what happened.
-- ERRORS:    those of fn_block_on_lockdown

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
