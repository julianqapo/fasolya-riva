-- 0181_orphan_product_images
--
-- RUNS ON: cloud
-- WHAT:    list_orphan_product_images: the business's active shop PC learns which files in its business's photo folder no
--          photo row points to any more (older than an hour), and removes them with its own login.
-- WHY:     A photo removed on a hybrid shop PC left its file in the cloud for good. Example: Riva replaces the burger's
--          photo three times; three old files stayed in the bucket, unseen and paid for.
-- MATCHES: sql/rpc/list_orphan_product_images.sql; sql/RULES.md IMAGE SYNC RULE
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
