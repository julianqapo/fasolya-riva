-- 0030_cloud_hourly_jobs_and_photo_storage
--
-- RUNS ON: cloud
-- WHAT:    run_cloud_hourly_jobs (cloud-mode businesses erase deleted customers' finished delivery records, CUSTOMER
--          ACCOUNT DELETION RULE step 2), and the storage policies of the product photo bucket (IMAGE SYNC RULE,
--          Storage policy): a business's staff (cloud mode) and its active local server may write files only under the
--          folder of their own business; any logged-in person may read photos (the menu shows them).
-- WHY:     Both were in the design notes but not yet in sql/ (found by the double check). The storage part runs only
--          where Supabase Storage exists.
-- MATCHES: sql/rpc/run_cloud_hourly_jobs.sql

-- rpc/run_cloud_hourly_jobs.sql
CREATE PROCEDURE public.run_cloud_hourly_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; c record;
BEGIN
  -- CUSTOMER ACCOUNT DELETION RULE step 2, cloud mode: each cloud-mode business erases its own delivery records of
  -- deleted customers, one business at a time, each erase in its own transaction
  FOR b IN SELECT id FROM public.business WHERE sync_type = 'cloud' AND closed_at IS NULL ORDER BY id LOOP
    FOR c IN SELECT DISTINCT t.id_customer FROM public.customer_order_tracking t JOIN public.customer cu ON cu.id = t.id_customer AND cu.is_deleted
              WHERE t.id_business = b.id AND t.status IN ('delivered', 'picked_up', 'cancelled')
                AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
                AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL) LOOP
      PERFORM public.erase_customer_delivery_data(b.id, c.id_customer);
      COMMIT;
    END LOOP;
  END LOOP;
END
$$;
ALTER PROCEDURE public.run_cloud_hourly_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_cloud_hourly_jobs() FROM PUBLIC;

DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE $p$CREATE POLICY products_read ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'products')$p$;
    EXECUTE $p$CREATE POLICY products_write_own_folder ON storage.objects FOR INSERT TO authenticated
      WITH CHECK (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business()), (SELECT public.fn_rls_server_business()))::text)$p$;
    EXECUTE $p$CREATE POLICY products_update_own_folder ON storage.objects FOR UPDATE TO authenticated
      USING (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business()), (SELECT public.fn_rls_server_business()))::text)
      WITH CHECK (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business()), (SELECT public.fn_rls_server_business()))::text)$p$;
    EXECUTE $p$CREATE POLICY products_delete_own_folder ON storage.objects FOR DELETE TO authenticated
      USING (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business()), (SELECT public.fn_rls_server_business()))::text)$p$;
  END IF;
END $$;
