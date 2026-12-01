-- 0164_shop_pc_report
--
-- RUNS ON: cloud
-- WHAT:    New report_local_server: the active shop PC tells the cloud how far its first copy is and how many changes wait
--          on it. get_local_server_status adds what it reported (copy, unsent, pc_seen_at), when the cloud last received
--          its changes (last_synced_at) and sync_problem (OUT_OF_TOUCH, STUCK). apply_sync_batch records last_synced_at.
-- WHY:     The owner on the cloud saw neither the copy's progress nor whether the shop's changes still arrived. Example:
--          the shop's internet is down since 21:10 yesterday; the card now says so in red, so the owner knows the cloud
--          copy is old.
-- MATCHES: sql/rpc/report_local_server.sql, sql/rpc/get_local_server_status.sql, sql/rpc/apply_sync_batch.sql
CREATE FUNCTION public.report_local_server(p_copied bigint, p_to_copy bigint, p_unsent integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'only a hybrid business has a shop PC copy and queue', 'business', v_biz);
  END IF;
  IF (p_copied IS NULL) <> (p_to_copy IS NULL) OR (p_copied IS NULL AND p_unsent IS NULL)
     OR COALESCE(p_copied < 0 OR p_copied > p_to_copy, false) OR COALESCE(p_unsent < 0, false) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the rows copied of the rows to copy, and / or the changes waiting', 'business_sync', v_biz);
  END IF;
  UPDATE public.business_sync
     SET copy_rows          = CASE WHEN p_copied IS NULL THEN copy_rows ELSE p_copied END,
         copy_total         = CASE WHEN p_copied IS NULL THEN copy_total ELSE p_to_copy END,
         copy_reported_at   = CASE WHEN p_copied IS NULL THEN copy_reported_at ELSE pg_catalog.now() END,
         unsent_count       = COALESCE(p_unsent, unsent_count),
         unsent_reported_at = CASE WHEN p_unsent IS NULL THEN unsent_reported_at ELSE pg_catalog.now() END,
         updated_at         = pg_catalog.now()
   WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('ok', true);
END
$$;
ALTER FUNCTION public.report_local_server(bigint, bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.report_local_server(bigint, bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_local_server(bigint, bigint, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_local_server_status()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE; v_type public.sync_type; w record; v_seen timestamptz; v_unsent integer; v_problem text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business;
  SELECT sync_type INTO v_type FROM public.business WHERE id = l.o_id_business;
  SELECT username, is_admin INTO w FROM public.staff WHERE id_business = l.o_id_business AND id = s.pending_requested_by;
  -- only what the active PC reported since it was approved counts (an older PC's numbers mean nothing now); a PC with no
  -- approval time (made active before 0047 kept it) counts from the beginning
  IF s.id_local_server IS NOT NULL THEN
    v_seen := NULLIF(GREATEST(COALESCE(s.copy_reported_at, '-infinity'), COALESCE(s.unsent_reported_at, '-infinity')), '-infinity');
    IF v_seen < COALESCE(s.server_approved_at, '-infinity') THEN v_seen := NULL; END IF;
    v_unsent := CASE WHEN s.unsent_reported_at >= COALESCE(s.server_approved_at, '-infinity') THEN s.unsent_count END;
    IF v_type = 'hybrid' AND s.switch_requested_to IS NULL THEN
      v_problem := CASE
        WHEN COALESCE(v_seen, s.server_approved_at, '-infinity') < pg_catalog.now() - interval '30 minutes' THEN 'OUT_OF_TOUCH'
        WHEN v_unsent > 0 AND GREATEST(COALESCE(s.last_synced_at, '-infinity'), COALESCE(s.server_approved_at, '-infinity'),
                          COALESCE(s.switch_requested_at, '-infinity')) < pg_catalog.now() - interval '30 minutes' THEN 'STUCK'
      END;
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', v_type, 'switch_requested_to', s.switch_requested_to,
    'has_server', s.id_local_server IS NOT NULL,
    'approved_at', CASE WHEN s.id_local_server IS NOT NULL THEN s.server_approved_at END,
    'owner_pos_login', EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL),
    'pending', CASE WHEN s.pending_local_server IS NOT NULL THEN pg_catalog.jsonb_build_object('id', s.pending_local_server,
      'requested_by', CASE WHEN w.is_admin THEN NULL ELSE w.username END, 'by_owner', COALESCE(w.is_admin, false),
      'requested_at', s.pending_requested_at) END,
    -- the copy under way: reported by this PC, not finished, and no later "waiting" report (which only comes once it is done)
    'copy', CASE WHEN s.id_local_server IS NOT NULL AND s.copy_reported_at >= COALESCE(s.server_approved_at, '-infinity') AND s.copy_rows < s.copy_total
                  AND (s.unsent_reported_at IS NULL OR s.unsent_reported_at < s.copy_reported_at)
             THEN pg_catalog.jsonb_build_object('rows', s.copy_rows, 'to_copy', s.copy_total) END,
    'unsent', v_unsent, 'last_synced_at', s.last_synced_at, 'pc_seen_at', v_seen, 'sync_problem', v_problem);
END
$$;
ALTER FUNCTION public.get_local_server_status() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_local_server_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_local_server_status() TO authenticated;

CREATE OR REPLACE FUNCTION public.apply_sync_batch(p_rows jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid; v_type public.sync_type; x jsonb; v_t text; v_cols text; v_pk text;
  v_set text; v_n integer := 0; v_queue bigint; v_dropped jsonb := '[]'::jsonb; v_ins integer; v_same boolean; v_append boolean;
  v_top bigint;
BEGIN
  IF COALESCE(v_claims ->> 'login_kind', '') <> 'sync' THEN PERFORM public.fn_raise('NO_PERMISSION', 'not a sync account', NULL, NULL); END IF;
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  PERFORM pg_catalog.pg_advisory_xact_lock(v_biz);
  SELECT s.id_local_server, b.sync_type INTO v_server, v_type FROM public.business_sync s JOIN public.business b ON b.id = s.id_business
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
  BEGIN
    FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) ORDER BY (value ->> 'queue_id')::bigint LOOP
      v_queue := (x ->> 'queue_id')::bigint;
      v_t := x ->> 'table_name';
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
          v_t, v_t, (SELECT pg_catalog.string_agg(pg_catalog.format('t.%1$I = p.%1$I', a.attname), ' AND ')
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
              v_t, v_t, (SELECT pg_catalog.string_agg('t.' || pg_catalog.quote_ident(a.attname), ', ') FROM pg_catalog.pg_index i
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
  RETURN pg_catalog.jsonb_build_object('applied', v_n, 'dropped', v_dropped, 'last_applied_queue_id', v_top);
END
$$;
-- Its own owner, which owns no other function (RPC ONLY RULE point 5): the cloud's triggers skip a sync push only
-- while the current role is exactly fasolya_sync_apply (0025, 0033).
ALTER FUNCTION public.apply_sync_batch(jsonb) OWNER TO fasolya_sync_apply;
REVOKE ALL ON FUNCTION public.apply_sync_batch(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_sync_batch(jsonb) TO authenticated;
