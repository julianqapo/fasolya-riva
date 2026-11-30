-- 0160_download_rows
--
-- RUNS ON: cloud
-- WHAT:    New function download_rows: the business's active shop PC copies the whole business from the cloud, page by page
--          (LOCAL START RULE).
-- WHY:     Switching to the shop PC (SWITCH FROM CLOUD TO HYBRID step 3) and a new or reinstalled shop PC start from a full
--          copy of the cloud, but the PC's cloud login could read only a few tables (the server read policies), and never
--          the staff's password hashes it needs to check logins without internet.
--          Example: Riva switches to her new mini-PC on Monday; without this it could copy neither her menu nor her
--          waiters' logins, and no tablet could log in.
-- MATCHES: sql/rpc/download_rows.sql; design notes LOCAL START RULE
CREATE FUNCTION public.download_rows(p_table text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_tables text[]; v_pk text; v_rows jsonb;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'the cloud copies a business only once it is frozen for the shop PC', 'business', v_biz);
  END IF;
  -- group 1 is exactly the tables with the SYNC LOCK GUARD (SYNC PUSH CHECK point 1): no second list to keep
  SELECT pg_catalog.array_agg(c.relname::text ORDER BY c.relname) INTO v_tables FROM pg_catalog.pg_class c
   WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
     AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard');
  v_tables := ARRAY['business', 'business_sync'] || v_tables;
  IF p_table IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('tables', pg_catalog.to_jsonb(v_tables),
      'log_max_id', COALESCE((SELECT pg_catalog.max(id) FROM public.log WHERE id_business = v_biz), 0));
  END IF;
  IF NOT (p_table = ANY (v_tables)) OR p_offset IS NULL OR p_offset < 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a table of the list, from row 0 on', NULL, NULL);
  END IF;
  -- the table's primary key, so the pages never overlap (the name came from the catalog list above, never the request)
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY k.ord) INTO v_pk
    FROM pg_catalog.pg_index i CROSS JOIN LATERAL pg_catalog.unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
   WHERE i.indrelid = pg_catalog.format('public.%I', p_table)::regclass AND i.indisprimary;
  EXECUTE pg_catalog.format('SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(x)), ''[]'') FROM (SELECT * FROM public.%I WHERE %I = $1 ORDER BY %s OFFSET $2 LIMIT 1000) x',
    p_table, CASE WHEN p_table = 'business' THEN 'id' ELSE 'id_business' END, v_pk) INTO v_rows USING v_biz, p_offset;
  RETURN pg_catalog.jsonb_build_object('rows', v_rows);
END
$$;
ALTER FUNCTION public.download_rows(text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.download_rows(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.download_rows(text, integer) TO authenticated;
