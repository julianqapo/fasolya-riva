-- admin_record_backup(p_name text, p_file_name text, p_size_bytes bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The nightly backup workflow (.github/workflows/backup.yml) reports a copy that reached Cloudflare R2, as its last
--            step, so the admin app sees the newest copy and the alert job sees a night with none (admin_backup_run, 0383).
--            Why only after the copy was sent: a run that fails cannot report, so the missing row is the alarm.
--            Example: from 16 to 19 December 2026 every run failed in 4 seconds; with this report the admin app would have
--            said "no backup since 15 December" on the 17th.
-- INPUTS:    p_name        the folder in the bucket (BACKUP_NAME: production; dev until 2026-12-22)
--            p_file_name   the copy's file name
--            p_size_bytes  its size
-- OUTPUT:    {"id"}, or {"id", "already": true} when this copy was reported before (a re-run of the step): nothing saved
-- TABLES:    admin_backup_run (insert, read)
-- LOCKS:     the UNIQUE (name, file_name): the same copy reported twice at once saves one row
-- CHECKS:    a folder of 1 to 40 lower-case letters, digits and hyphens, a file name of 1 to 200 characters with no control
--            character, a size over 1024 bytes (INVALID_VALUE); the table holds the same rules (DATABASE IS THE GATE)
-- CALLED BY: the backup workflow, with the database owner's connection it copies through (BACKUP_DB_URL)
-- ACCESS:    granted to no login (REVOKE FROM PUBLIC): no app, shop PC or customer can say a backup was made.
--            SECURITY DEFINER, SET search_path = ''. No admin_action row: the workflow is no admin.
-- ERRORS:    INVALID_VALUE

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
