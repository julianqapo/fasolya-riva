-- 0071_cloud_sync_position
--
-- RUNS ON: cloud
-- WHAT:    apply_sync_batch raises business_sync.last_applied_queue_id to the batch's highest queue id, in the same
--          transaction as the rows, and returns it. New get_sync_position(): the active local server reads it.
--          approve_local_server and switch_step('freeze_for_hybrid') set it back to NULL: a new server, or a fresh local
--          database after a switch to hybrid, numbers its queue from 1 again. Owners and grants of the replaced
--          functions are unchanged (apply_sync_batch stays fasolya_sync_apply's).
-- WHY:     SYNC POSITION RULE. Saved with the rows, the number goes back with them when the cloud is restored to an
--          earlier time, so it always says exactly which sent rows the cloud lost. Example: restored to 18:00, the cloud
--          says 3,200; Riva's PC sent up to 5,000 and sends 3,201-5,000 again.
-- MATCHES: sql/rpc/apply_sync_batch.sql, sql/rpc/get_sync_position.sql, sql/rpc/approve_local_server.sql,
--          sql/rpc/switch_step.sql, sql/RULES.md SYNC POSITION RULE

-- rpc/apply_sync_batch.sql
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
  UPDATE public.business_sync SET last_applied_queue_id = GREATEST(last_applied_queue_id, v_top), updated_at = pg_catalog.now()
   WHERE id_business = v_biz RETURNING last_applied_queue_id INTO v_top;
  IF pg_catalog.jsonb_array_length(v_dropped) > 0 THEN
    PERFORM public.log_system_error(v_biz, 'sync', 'SYNC_TABLE_REFUSED', 'sync push rows for tables that never sync were dropped',
      pg_catalog.jsonb_build_object('rows', v_dropped), 'critical');
  END IF;
  RETURN pg_catalog.jsonb_build_object('applied', v_n, 'dropped', v_dropped, 'last_applied_queue_id', v_top);
END
$$;

-- rpc/approve_local_server.sql
CREATE OR REPLACE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_old_server uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, password typed in the last 10 minutes

  IF p_id_local_server IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'which server?', NULL, NULL); END IF;
  SELECT id_local_server INTO v_old_server FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), last_applied_queue_id = NULL,
         updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  -- the record (0048): a Log row where the cloud's Log takes writes (cloud mode); server_approved_at always
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('id_local_server', pg_catalog.jsonb_build_object('old_value', v_old_server, 'new_value', p_id_local_server)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;

-- rpc/switch_step.sql
CREATE OR REPLACE FUNCTION public.switch_step(p_step text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_req text;
BEGIN
  SELECT switch_requested_to INTO v_req FROM public.business_sync WHERE id_business = v_biz;
  IF p_step = 'freeze_for_hybrid' AND v_req = 'hybrid' THEN
    UPDATE public.business SET sync_type = 'hybrid' WHERE id = v_biz;
    UPDATE public.business_sync SET last_applied_queue_id = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  -- step 3 only after step 2 froze the cloud (sync_type is already 'hybrid'): never two places taking writes at once
  ELSIF p_step = 'hybrid_started' AND v_req = 'hybrid' AND (SELECT sync_type FROM public.business WHERE id = v_biz) = 'hybrid' THEN
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSIF p_step = 'finish_to_cloud' AND v_req = 'cloud' THEN
    UPDATE public.business SET sync_type = 'cloud' WHERE id = v_biz;
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'this step does not match the switch in progress', 'business_sync', v_biz);
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz));
END
$$;

-- rpc/get_sync_position.sql
CREATE FUNCTION public.get_sync_position()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_last bigint;
BEGIN
  SELECT last_applied_queue_id INTO v_last FROM public.business_sync WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('last_applied_queue_id', COALESCE(v_last, 0));
END
$$;
ALTER FUNCTION public.get_sync_position() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_sync_position() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_sync_position() TO authenticated;
