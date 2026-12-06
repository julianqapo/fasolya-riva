-- mark_product_image_sent(p_id_business bigint, p_id_product_img bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   IMAGE SYNC RULE: AFTER the cloud accepted a photo's file, the shop PC's photo worker marks it uploaded. It is a
--            normal local write, so the row reaches the cloud through sync and customers see the photo from then on.
--            Upload first, mark second: a mark lost in a crash only sends the same file once more.
-- INPUTS:    the business (the shop PC's own); the photo
-- OUTPUT:    {"marked": true} or {"marked": false} (removed meanwhile, already marked, or lost)
-- TABLES:    product_img (update)
-- LOCKS:     the business lock (fn_block_on_lockdown); the photo row (one compare-and-set UPDATE)
-- CHECKS:    a photo of this business made on this PC and not yet marked
-- CALLED BY: the local server's photo worker (shop-pc/server/src/cloud/photos.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
--            No Log row: nobody did it; the person who added the photo has their Log row (add_product_image).
-- ERRORS:    those of fn_block_on_lockdown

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
