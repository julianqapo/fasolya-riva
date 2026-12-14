-- 0329_download_rows_big_business
--
-- RUNS ON: cloud
-- WHAT:    download_rows may take up to 55 seconds a call (statement_timeout, as get_sync_checksum since 0220), takes the last id
--          the shop PC has (p_after) for a table keyed by its id instead of how many rows to skip, counts the rows to copy one
--          table a call (p_count true), and gives the list alone without counting (p_table NULL, p_count false). Both new
--          inputs come last with a default, so an older program's call (p_table, p_offset) is answered as before.
-- WHY:     The cloud stops a call after 8 seconds. On years of a busy restaurant the count of every table in one call and the
--          last pages (OFFSET reads and drops every row before the page) took longer, so the first copy or the old Log rows
--          failed again and again, and the move back to the cloud waits for the Log (sync_barrier_lock: LOG). Example: Riva's 2
--          million Log rows; page 1,800 skipped 1.8 million rows first and timed out at every try.
-- SAFE:    It only reads, as before. The 2-input form is dropped and every call with 2 inputs still works.
-- MATCHES: sql/rpc/download_rows.sql
-- TESTS:   sql_test/attack/44_download.sql D07 (after an id, counted one table a call, the list alone; refused: a table not keyed
--          by its id, a negative id, another business's rows never), 11_input_list.sql

DROP FUNCTION public.download_rows(text, integer);

-- rpc/download_rows.sql
CREATE FUNCTION public.download_rows(p_table text, p_offset integer, p_after bigint DEFAULT NULL, p_count boolean DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET statement_timeout = '55s'
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_tables text[]; v_pk text; v_rows jsonb; v_t text; v_n bigint; v_total bigint := 0;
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
    IF NOT COALESCE(p_count, true) THEN   -- the list alone: the program counts one table a call (0329)
      RETURN pg_catalog.jsonb_build_object('tables', pg_catalog.to_jsonb(v_tables),
        'log_max_id', COALESCE((SELECT pg_catalog.max(id) FROM public.log WHERE id_business = v_biz), 0));
    END IF;
    -- how many rows the copy brings, for the setup page's progress; the Log is copied later, in the background
    FOREACH v_t IN ARRAY v_tables LOOP
      CONTINUE WHEN v_t = 'log';
      EXECUTE pg_catalog.format('SELECT pg_catalog.count(*) FROM public.%I WHERE %I = $1', v_t,
        CASE WHEN v_t = 'business' THEN 'id' ELSE 'id_business' END) INTO v_n USING v_biz;
      v_total := v_total + v_n;
    END LOOP;
    RETURN pg_catalog.jsonb_build_object('tables', pg_catalog.to_jsonb(v_tables),
      'log_max_id', COALESCE((SELECT pg_catalog.max(id) FROM public.log WHERE id_business = v_biz), 0), 'total_rows', v_total);
  END IF;
  IF NOT (p_table = ANY (v_tables)) OR p_offset IS NULL OR p_offset < 0 OR p_after < 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a table of the list, from row 0 on', NULL, NULL);
  END IF;
  IF COALESCE(p_count, false) THEN   -- one table's rows, for the setup page's progress (0329)
    EXECUTE pg_catalog.format('SELECT pg_catalog.count(*) FROM public.%I WHERE %I = $1', p_table,
      CASE WHEN p_table = 'business' THEN 'id' ELSE 'id_business' END) INTO v_n USING v_biz;
    RETURN pg_catalog.jsonb_build_object('count', v_n);
  END IF;
  -- the table's primary key, so the pages never overlap (the name came from the catalog list above, never the request)
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY k.ord) INTO v_pk
    FROM pg_catalog.pg_index i CROSS JOIN LATERAL pg_catalog.unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
   WHERE i.indrelid = pg_catalog.format('public.%I', p_table)::regclass AND i.indisprimary;
  IF p_after IS NOT NULL THEN
    -- after the last id the PC has (0329): only a table whose key ends in its id, so the pages never overlap or skip
    IF v_pk NOT IN ('id', 'id_business, id') THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'only a table keyed by its id is asked for after an id', NULL, NULL);
    END IF;
    EXECUTE pg_catalog.format('SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(x)), ''[]'') FROM (SELECT * FROM public.%I WHERE %I = $1 AND id > $2 ORDER BY %s LIMIT 1000) x',
      p_table, CASE WHEN p_table = 'business' THEN 'id' ELSE 'id_business' END, v_pk) INTO v_rows USING v_biz, p_after;
  ELSE
    EXECUTE pg_catalog.format('SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(x)), ''[]'') FROM (SELECT * FROM public.%I WHERE %I = $1 ORDER BY %s OFFSET $2 LIMIT 1000) x',
      p_table, CASE WHEN p_table = 'business' THEN 'id' ELSE 'id_business' END, v_pk) INTO v_rows USING v_biz, p_offset;
  END IF;
  RETURN pg_catalog.jsonb_build_object('rows', v_rows);
END
$$;
ALTER FUNCTION public.download_rows(text, integer, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.download_rows(text, integer, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.download_rows(text, integer, bigint, boolean) TO authenticated;
