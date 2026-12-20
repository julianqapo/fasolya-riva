-- 0383_admin_backup_report
--
-- RUNS ON: cloud
-- WHAT:    admin_record_backup: the nightly backup workflow reports each copy that reached Cloudflare R2 into admin_backup_run
--          (its last step); admin_list_backups: the admin app's backup card, the last 30 copies and whether a night is missing
--          (no copy in 26 hours).
-- WHY:     Owner, 2026-12-20: the admin app watches the backup. From 16 to 19 December 2026 every night's copy failed and
--          nobody noticed; a copy that does not report is now seen the next day.
-- SAFE:    Two new functions; nothing saved changes.
-- MATCHES: sql/rpc/admin_record_backup.sql, sql/rpc/admin_list_backups.sql, sql/tables/admin_backup_run.sql (header),
--          .github/workflows/backup.yml
-- TESTS:   sql_test/attack/122_admin_backups.sql

-- sql/rpc/admin_record_backup.sql
CREATE FUNCTION public.admin_record_backup(p_name text, p_file_name text, p_size_bytes bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id bigint;
BEGIN
  IF COALESCE(p_name, '') !~ '^[a-z0-9-]{1,40}$' OR pg_catalog.char_length(COALESCE(p_file_name, '')) NOT BETWEEN 1 AND 200
     OR p_file_name ~ '[[:cntrl:]]' OR COALESCE(p_size_bytes, 0) <= 1024 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a folder name, a file name of 1 to 200 characters and a size over 1024 bytes', 'admin_backup_run', NULL);
  END IF;
  INSERT INTO public.admin_backup_run (name, file_name, size_bytes) VALUES (p_name, p_file_name, p_size_bytes)
  ON CONFLICT (name, file_name) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT id INTO v_id FROM public.admin_backup_run WHERE name = p_name AND file_name = p_file_name;
    RETURN pg_catalog.jsonb_build_object('id', v_id, 'already', true);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.admin_record_backup(text, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_record_backup(text, text, bigint) FROM PUBLIC;

-- sql/rpc/admin_list_backups.sql
CREATE FUNCTION public.admin_list_backups()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_latest timestamptz;
BEGIN
  PERFORM public.fn_admin_login(false);
  SELECT pg_catalog.max(finished_at) INTO v_latest FROM public.admin_backup_run;
  RETURN pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', r.id, 'name', r.name, 'file_name', r.file_name,
              'size_bytes', r.size_bytes, 'finished_at', r.finished_at) ORDER BY r.finished_at DESC, r.id DESC)
              FROM (SELECT * FROM public.admin_backup_run ORDER BY finished_at DESC, id DESC LIMIT 30) r), '[]'::jsonb),
    'latest_at', v_latest,
    'missing', COALESCE(v_latest < pg_catalog.now() - interval '26 hours', true));
END
$$;
ALTER FUNCTION public.admin_list_backups() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_backups() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_backups() TO authenticated;
