-- 0041_photos_need_manage_menu
--
-- RUNS ON: cloud
-- WHAT:    Creates the storage bucket 'products' if it is missing, and the photo write policies (insert, update,
--          delete) now need, for a staff login, the owner or the manage_menu permission (fn_rls_staff_business_with).
--          The local server's login keeps its own folder (IMAGE SYNC RULE). Runs only where Supabase Storage exists.
-- WHY:     Owner's decision, 2026-11-22: the staff who may add products may add, change and delete their photos, and
--          nobody else. Example: Ali, a waiter with no menu rights, could replace the burger photo. And the bucket was
--          never created by a migration (SQL FIRST RULE): on the dev project it did not exist, so no upload could work.
-- MATCHES: sql/RULES.md IMAGE SYNC RULE (Storage policy); sql/rpc/fn_rls_staff_business_with.sql

DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.objects') IS NOT NULL THEN
    INSERT INTO storage.buckets (id, name, public) VALUES ('products', 'products', false) ON CONFLICT (id) DO NOTHING;
    EXECUTE $p$ALTER POLICY products_write_own_folder ON storage.objects
      WITH CHECK (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business_with(ARRAY['manage_menu'])), (SELECT public.fn_rls_server_business()))::text)$p$;
    EXECUTE $p$ALTER POLICY products_update_own_folder ON storage.objects
      USING (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business_with(ARRAY['manage_menu'])), (SELECT public.fn_rls_server_business()))::text)
      WITH CHECK (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business_with(ARRAY['manage_menu'])), (SELECT public.fn_rls_server_business()))::text)$p$;
    EXECUTE $p$ALTER POLICY products_delete_own_folder ON storage.objects
      USING (bucket_id = 'products' AND (storage.foldername(name))[1] =
        COALESCE((SELECT public.fn_rls_staff_business_with(ARRAY['manage_menu'])), (SELECT public.fn_rls_server_business()))::text)$p$;
  END IF;
END $$;
