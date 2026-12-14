-- download_rows(p_table text, p_offset integer, p_after bigint DEFAULT NULL, p_count boolean DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   LOCAL START RULE (design notes) step 1: the business's active local server copies the whole business from the
--            cloud, one page of one table at a time: every table of group 1, BOTH, SYNCED (WHERE EACH TABLE EXISTS), plus
--            Business and business_sync. The rows come exactly as the cloud holds them, the staff's password hashes too,
--            because the shop PC checks logins itself from them (LOCAL LOGIN RULE); only this business's active server ever
--            receives them. p_table NULL: the list of tables to copy, and the highest Log id (step 2: the local Log
--            numbering starts past it, so a new local Log row never takes an id an old one will arrive with), and how many
--            rows the copy will bring (every listed table but the Log, which follows in the background), so the setup
--            page shows "1,240 of 3,000 records" and a percentage, not only a spinner.
--            Big businesses (0329): up to 55 seconds a call (statement_timeout, which Supabase's API takes from the function,
--            as get_sync_checksum's, 0220; 8 seconds otherwise); a page of a table keyed by its id is asked for by the last id
--            the PC has (p_after: each page as fast as the first), never by how many rows to skip (p_offset: the database reads
--            and drops every row before it, so each page was slower than the last); and the rows to copy are counted one
--            table a call (p_count) after the list (p_count false). Why: years of a busy restaurant made the last pages and
--            the count of every table in one call longer than 8 seconds, so the copy, or the Log copy that the move back to
--            the cloud waits for (sync_barrier_lock: LOG), failed again and again. Example: Riva's 2 million Log rows; page
--            1,800 skipped 1.8 million rows first and timed out every try. An older program's call (no p_after, no p_count) is
--            answered as before.
-- INPUTS:    the table (one of that list; server: the program asks for each in turn), and how many rows of it it already has
--            (p_offset, from 0); or the last id it has (p_after, a table keyed by id: (id_business, id), or Business's own id);
--            p_count true with a table: only how many rows of it the copy brings; p_count false with no table: the list
--            without counting (NULL: counted, as before)
-- OUTPUT:    p_table NULL: {"tables": [...], "log_max_id": n, "total_rows": n (left out when p_count is false)};
--            p_count true: {"count": n}; else {"rows": [up to 1000 rows, in primary key order]}
-- TABLES:    every group-1 table, business, business_sync (read)
-- LOCKS:     the business lock (fn_server_login); the copy is consistent because the cloud takes no writes for a hybrid
--            business (SYNC LOCK GUARD; the switch froze it, SWITCH FROM CLOUD TO HYBRID step 2)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business is hybrid, so the cloud is
--            frozen (SYNC_NOT_HYBRID: a cloud-mode business could change during the copy); a table of the list and an
--            offset of 0 or more, an id of 0 or more and only for a table keyed by its id (INVALID_VALUE)
-- CALLED BY: the local server program (shop-pc/server/src/start/download.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, SYNC_NOT_HYBRID, INVALID_VALUE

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
