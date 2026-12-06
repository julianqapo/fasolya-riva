-- list_orphan_product_images() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   IMAGE SYNC RULE, hybrid: a photo removed on the shop PC leaves its file in the cloud's 'products' bucket once its
--            delete reached the cloud. The business's active shop PC asks for those files (in its business's folder, with no
--            photo row pointing to them, older than an hour) and removes them with its own login (the bucket's delete
--            policy). Why a list on the cloud and not a note on the PC: it still finds a file whose removal failed or was
--            cut off by a restart, so nothing is left behind for good. Why an hour: the PC sends a file only after its row
--            reached the cloud, but a file of a photo removed at that same moment must not be taken while its delete is on
--            its way.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    [the files' paths], at most 200, oldest first
-- TABLES:    product_img (read), storage.objects (read), business_sync (read, through fn_server_login)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the shop PC's photo worker (shop-pc/server/src/cloud/photos.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.list_orphan_product_images()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v jsonb;
BEGIN
  SELECT COALESCE(pg_catalog.jsonb_agg(x.name ORDER BY x.created_at), '[]'::jsonb) INTO v
    FROM (SELECT o.name, o.created_at FROM storage.objects o
           WHERE o.bucket_id = 'products' AND o.name LIKE v_biz::text || '/products/%'
             AND o.created_at < pg_catalog.now() - interval '1 hour'
             AND NOT EXISTS (SELECT 1 FROM public.product_img i WHERE i.id_business = v_biz AND i.cloud_path = o.name)
           ORDER BY o.created_at LIMIT 200) x;
  RETURN v;
END
$$;
ALTER FUNCTION public.list_orphan_product_images() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_orphan_product_images() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_orphan_product_images() TO authenticated;
