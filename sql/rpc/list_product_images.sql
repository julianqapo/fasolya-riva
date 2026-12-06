-- list_product_images(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   IMAGE SYNC RULE: the shop PC's photo worker reads every photo row of its business, to send the new ones to the
--            cloud, fetch from the cloud the files this PC does not have yet, and find files left behind on its disk.
--            "queued": the row itself has not reached the cloud yet (a sync_queue row not completed); its file is sent only
--            after the row, so the cloud never holds a file without its row.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    [{id, id_product, cloud_path, local_path, is_uploaded, queued}], by id
-- TABLES:    product_img, sync_queue (read)
-- LOCKS:     none: a read
-- CHECKS:    none: the program's own role, for its own business
-- CALLED BY: the local server's photo worker (shop-pc/server/src/cloud/photos.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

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
