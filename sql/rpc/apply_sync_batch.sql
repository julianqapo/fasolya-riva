-- apply_sync_batch(p_rows jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Hybrid: the ONE gate through which a local server's queued rows reach the cloud (SYNC CREDENTIAL RULE, SYNC PUSH CHECK,
--            SYNC BATCH RULE). Trusts nothing in the request: the business comes from the sync account's login, the server must
--            be the active one, the business must still be hybrid, every row must be of this business (else the whole batch is
--            refused) and of a group-1 table (else that row is dropped and logged). Then, with the triggers skipping (SYNC PUSH SESSION
--            RULE: app.sync_push = on; trg_reservation_discharge_joins and the append-only guards still run), applies the rows strictly in queue order,
--            skipping every row at or below its position (SYNC POSITION RULE point 3, 0263: a batch sent again after its reply was lost): upsert
--            on the table's real primary key with only the payload's columns; append-only tables insert or, when the row exists,
--            compare it (a retry is skipped, a different row is an id collision); deletes by primary key. In the same
--            transaction it raises business_sync.last_applied_queue_id to the batch's highest queue id (SYNC POSITION RULE),
--            so a restored cloud tells the local server which sent rows it lost.
-- INPUTS:    [{queue_id, table_name, op ('upsert' | 'delete'), payload (the full row), sent_at}] in queue order. sent_at (0335,
--            optional): the shop PC's own clock as it sent the batch. Only how far that clock is from the cloud's is used
--            (app.sync_clock_skew, for this transaction): the rows' times come from the same clock, so the push triggers judge
--            "late" by it (fn_order_status_push). Missing, unreadable or more than 30 days off: 0, as before. Why: a PC 40 minutes
--            behind made every "Done" look 40 minutes late, so no customer was told their order was ready (the audit's 11).
-- OUTPUT:    {"applied": n, "skipped": rows already saved before, "dropped": [...], "last_applied_queue_id": the cloud's position after this batch}
-- TABLES:    every group-1 table (insert, update, delete), business_sync (read; last_applied_queue_id and last_synced_at updated), business (read),
--            system_error_log (insert)
-- LOCKS:     the business lock; the rows themselves by their upserts; the business_sync row by its update
-- CHECKS:    a sync login (NO_PERMISSION); the active server (SERVER_REPLACED); hybrid
--            (SYNC_NOT_HYBRID); paid time left (SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE); every row's business (SYNC_WRONG_BUSINESS); the table in group 1 (dropped, SYNC_TABLE_REFUSED)
-- CALLED BY: the local server's sync worker
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the business's active sync account. Owned by
--            fasolya_sync_apply, which owns no other function (RPC ONLY RULE point 5): only it can make the triggers skip.
--            Every list of the primary key's columns is in column order (ORDER BY a.attnum, 0328): the retry's comparison
--            matches (t.id_business, t.id) against the same order. Why: without it PostgreSQL may list them in any order, and a
--            row sent again would find no match and stop the sync as a false id collision.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, SYNC_NOT_HYBRID, SUBSCRIPTION_EXPIRED, SYNC_WRONG_BUSINESS, SYNC_ROW_FAILED (with the failing queue id)

CREATE FUNCTION public.apply_sync_batch(p_rows jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid; v_type public.sync_type; x jsonb; v_t text; v_cols text; v_pk text;
  v_set text; v_n integer := 0; v_queue bigint; v_dropped jsonb := '[]'::jsonb; v_ins integer; v_same boolean; v_append boolean;
  v_top bigint; v_pos bigint; v_skipped integer := 0; v_skew double precision;
BEGIN
  IF COALESCE(v_claims ->> 'login_kind', '') <> 'sync' THEN PERFORM public.fn_raise('NO_PERMISSION', 'not a sync account', NULL, NULL); END IF;
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  PERFORM pg_catalog.pg_advisory_xact_lock(v_biz);
  SELECT s.id_local_server, b.sync_type, COALESCE(s.last_applied_queue_id, 0) INTO v_server, v_type, v_pos FROM public.business_sync s JOIN public.business b ON b.id = s.id_business
   WHERE s.id_business = v_biz;
  IF v_server IS NULL OR v_server::text <> COALESCE(v_claims ->> 'id_local_server', '') THEN
    PERFORM public.fn_raise('SERVER_REPLACED', 'this server is not the business''s active server', 'business_sync', v_biz);
  END IF;
  IF v_type <> 'hybrid' THEN PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'the cloud is this business''s source of truth now', 'business', v_biz); END IF;
  -- SUBSCRIPTION RULE (0114): no paid time, no sync. The rows stay in the shop's sync_queue and are sent, in order, once the
  -- business pays (read here, not through fn_require_subscription: this function's owner owns no other function)
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND subscribed_until > pg_catalog.now()) THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED', 'no paid time left: sync waits until the business subscribes', 'business', v_biz);
  END IF;
  -- SYNC PUSH CHECK, once for the whole batch: the business of every row; rows for tables outside group 1 are dropped
  FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) LOOP
    IF (x -> 'payload' ->> 'id_business') IS DISTINCT FROM v_biz::text THEN
      PERFORM public.fn_raise('SYNC_WRONG_BUSINESS', 'a row of another business, or with none', 'sync_queue', (x ->> 'queue_id')::bigint);
    END IF;
  END LOOP;
  -- SYNC PUSH SESSION RULE: the cloud saves exactly what the local server sent. Every trigger of group 1 skips while this
  -- flag is on and the role is fasolya_sync_apply (their WHEN clause, 0033); hosted Supabase refuses session_replication_role.
  PERFORM pg_catalog.set_config('app.sync_push', 'on', true);
  -- the PC's clock against this one (0335), never trusted beyond 30 days and never able to stop the sync
  BEGIN
    v_skew := EXTRACT(EPOCH FROM pg_catalog.now() - (p_rows -> 0 ->> 'sent_at')::timestamptz);
  EXCEPTION WHEN OTHERS THEN v_skew := NULL;
  END;
  IF v_skew IS NULL OR v_skew <> v_skew OR abs(v_skew) > 2592000 THEN v_skew := 0; END IF;
  PERFORM pg_catalog.set_config('app.sync_clock_skew', v_skew::text, true);
  BEGIN
    FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) ORDER BY (value ->> 'queue_id')::bigint LOOP
      v_queue := (x ->> 'queue_id')::bigint;
      v_t := x ->> 'table_name';
      -- SYNC POSITION RULE point 3 (0263): the cloud already has this row and every later version of it up to its position, so it is never
      -- written again. Why: an older copy of a bill clashed with the newer rows. Example: table 5's bill closed and a new party
      -- seated there; the batch reached the cloud, its reply was lost, and every re-send failed on "table 5 has an open bill".
      IF v_queue <= v_pos THEN v_skipped := v_skipped + 1; CONTINUE; END IF;
      IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_trigger tg JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
                      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                     WHERE n.nspname = 'public' AND c.relname = v_t AND tg.tgname = 'trg_' || v_t || '_mirror_guard') THEN
        v_dropped := v_dropped || pg_catalog.jsonb_build_object('queue_id', v_queue, 'table_name', v_t);
        CONTINUE;
      END IF;
      SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY a.attnum) INTO v_pk
        FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
       WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND i.indisprimary;
      IF x ->> 'op' = 'delete' THEN
        EXECUTE pg_catalog.format('DELETE FROM public.%I t USING pg_catalog.jsonb_populate_record(NULL::public.%I, $1) p WHERE %s',
          v_t, v_t, (SELECT pg_catalog.string_agg(pg_catalog.format('t.%1$I = p.%1$I', a.attname), ' AND ' ORDER BY a.attnum)
                       FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
                      WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND i.indisprimary))
          USING x -> 'payload';
      ELSE
        -- only the payload's columns: an older local server's payload leaves a newer cloud column alone (RULE 4)
        SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY a.attnum),
               pg_catalog.string_agg(pg_catalog.format('%1$I = EXCLUDED.%1$I', a.attname), ', ' ORDER BY a.attnum)
          INTO v_cols, v_set
          FROM pg_catalog.pg_attribute a WHERE a.attrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND a.attnum > 0
           AND NOT a.attisdropped AND (x -> 'payload') ? a.attname;
        v_append := EXISTS (SELECT 1 FROM pg_catalog.pg_trigger tg JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
                             WHERE c.relname = v_t AND c.relnamespace = 'public'::regnamespace AND tg.tgname = 'trg_' || v_t || '_immutable');
        IF v_append THEN
          EXECUTE pg_catalog.format('INSERT INTO public.%I (%s) SELECT %s FROM pg_catalog.jsonb_populate_record(NULL::public.%I, $1) ON CONFLICT (%s) DO NOTHING',
            v_t, v_cols, v_cols, v_t, v_pk) USING x -> 'payload';
          GET DIAGNOSTICS v_ins = ROW_COUNT;
          IF v_ins = 0 THEN   -- a retry, or an id collision: compare the shared columns, both written out by the cloud
            EXECUTE pg_catalog.format('SELECT (SELECT pg_catalog.jsonb_object_agg(k, v) FROM pg_catalog.jsonb_each(pg_catalog.to_jsonb(t)) e(k, v) WHERE $1 ? k)
                = (SELECT pg_catalog.jsonb_object_agg(k, v) FROM pg_catalog.jsonb_each(pg_catalog.to_jsonb(p)) e(k, v) WHERE $1 ? k)
                FROM public.%I t, pg_catalog.jsonb_populate_record(NULL::public.%I, $1) p WHERE (%s) = (SELECT %s FROM pg_catalog.jsonb_populate_record(NULL::public.%I, $1))',
              v_t, v_t, (SELECT pg_catalog.string_agg('t.' || pg_catalog.quote_ident(a.attname), ', ' ORDER BY a.attnum) FROM pg_catalog.pg_index i
                           JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
                          WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND i.indisprimary), v_pk, v_t)
              INTO v_same USING x -> 'payload';
            IF NOT COALESCE(v_same, false) THEN
              RAISE EXCEPTION 'id collision on % %: the cloud already has a different row', v_t, x -> 'payload' ->> 'id';
            END IF;
          END IF;
        ELSE
          EXECUTE pg_catalog.format('INSERT INTO public.%I (%s) SELECT %s FROM pg_catalog.jsonb_populate_record(NULL::public.%I, $1) ON CONFLICT (%s) DO UPDATE SET %s',
            v_t, v_cols, v_cols, v_t, v_pk, v_set) USING x -> 'payload';
        END IF;
      END IF;
      v_n := v_n + 1;
    END LOOP;
  EXCEPTION WHEN OTHERS THEN
    -- FAILING ROW: say which queue row failed, so the worker marks only that one
    RAISE EXCEPTION USING MESSAGE = SQLERRM, ERRCODE = SQLSTATE,
      DETAIL = pg_catalog.json_build_object('code', 'SYNC_ROW_FAILED', 'table', 'sync_queue', 'id', v_queue)::text;
  END;
  PERFORM pg_catalog.set_config('app.sync_push', 'off', true);
  PERFORM pg_catalog.set_config('app.sync_clock_skew', '', true);
  -- SYNC POSITION RULE: saved with the rows, so a restore of the cloud moves it back together with them; never lowered here
  -- (a retry re-sends lower ids)
  SELECT pg_catalog.max((value ->> 'queue_id')::bigint) INTO v_top FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]'));
  UPDATE public.business_sync SET last_applied_queue_id = GREATEST(last_applied_queue_id, v_top), last_synced_at = pg_catalog.now(),
         updated_at = pg_catalog.now()
   WHERE id_business = v_biz RETURNING last_applied_queue_id INTO v_top;
  IF pg_catalog.jsonb_array_length(v_dropped) > 0 THEN
    PERFORM public.log_system_error(v_biz, 'sync', 'SYNC_TABLE_REFUSED', 'sync push rows for tables that never sync were dropped',
      pg_catalog.jsonb_build_object('rows', v_dropped), 'critical');
  END IF;
  RETURN pg_catalog.jsonb_build_object('applied', v_n, 'skipped', v_skipped, 'dropped', v_dropped, 'last_applied_queue_id', v_top);
END
$$;
-- Its own owner, which owns no other function (RPC ONLY RULE point 5): the cloud's triggers skip a sync push only
-- while the current role is exactly fasolya_sync_apply (0025, 0033).
ALTER FUNCTION public.apply_sync_batch(jsonb) OWNER TO fasolya_sync_apply;
REVOKE ALL ON FUNCTION public.apply_sync_batch(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_sync_batch(jsonb) TO authenticated;
