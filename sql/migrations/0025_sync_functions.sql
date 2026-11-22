-- 0025_sync_functions
--
-- RUNS ON: cloud
-- WHAT:    The cloud side of sync and mode switches: apply_sync_batch (the one gate for a local server's pushes, owned by
--          fasolya_sync_apply), push_system_errors, approve_local_server, request_mode_switch, go_back_to_cloud, and
--          switch_step (the local server's freeze / started / finish steps).
-- WHY:     SYNC RULES, SYNC CREDENTIAL RULE, SYNC PUSH CHECK, ONE ACTIVE SERVER RULE, SYNC BARRIER, SWITCH FROM CLOUD TO
--          HYBRID, GO BACK TO CLOUD.
-- MATCHES: sql/rpc/apply_sync_batch.sql, push_system_errors.sql, approve_local_server.sql, request_mode_switch.sql,
--          go_back_to_cloud.sql, switch_step.sql

-- rpc/apply_sync_batch.sql
CREATE FUNCTION public.apply_sync_batch(p_rows jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid; v_type public.sync_type; x jsonb; v_t text; v_cols text; v_pk text;
  v_set text; v_n integer := 0; v_queue bigint; v_dropped jsonb := '[]'::jsonb; v_ins integer; v_same boolean; v_append boolean;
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
  SET LOCAL session_replication_role = replica;   -- SYNC PUSH SESSION RULE: the cloud saves exactly what the local server sent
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
  SET LOCAL session_replication_role = origin;
  IF pg_catalog.jsonb_array_length(v_dropped) > 0 THEN
    PERFORM public.log_system_error(v_biz, 'sync', 'SYNC_TABLE_REFUSED', 'sync push rows for tables that never sync were dropped',
      pg_catalog.jsonb_build_object('rows', v_dropped), 'critical');
  END IF;
  RETURN pg_catalog.jsonb_build_object('applied', v_n, 'dropped', v_dropped);
END
$$;
ALTER FUNCTION public.apply_sync_batch(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_sync_batch(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_sync_batch(jsonb) TO authenticated;

-- rpc/push_system_errors.sql
CREATE FUNCTION public.push_system_errors(p_rows jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  INSERT INTO public.system_error_log (origin, id_business, id, table_name, record_id, id_staff, id_customer, error_source, error_code,
    error_message, error_details, severity, created_at, is_synced, counter)
  SELECT 'local', v_biz, (x ->> 'id')::bigint, x ->> 'table_name', (x ->> 'record_id')::bigint, (x ->> 'id_staff')::bigint,
         (x ->> 'id_customer')::uuid, (x ->> 'error_source')::public.error_source, x ->> 'error_code', x ->> 'error_message',
         COALESCE(x -> 'error_details', '{}'), (x ->> 'severity')::public.error_severity, COALESCE((x ->> 'created_at')::timestamptz, pg_catalog.now()),
         true, (x ->> 'counter')::bigint
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x
  ON CONFLICT (origin, id_business, id) DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('accepted', (SELECT pg_catalog.jsonb_agg(x -> 'id') FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x));
END
$$;
ALTER FUNCTION public.push_system_errors(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_system_errors(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.push_system_errors(jsonb) TO authenticated;

-- rpc/approve_local_server.sql
CREATE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF p_id_local_server IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'which server?', NULL, NULL); END IF;
  UPDATE public.business_sync SET id_local_server = p_id_local_server, updated_at = pg_catalog.now() WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;
ALTER FUNCTION public.approve_local_server(uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_local_server(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_local_server(uuid) TO authenticated;

-- rpc/request_mode_switch.sql
CREATE FUNCTION public.request_mode_switch(p_to public.sync_type)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_mode public.sync_type;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT sync_type INTO v_mode FROM public.business WHERE id = l.o_id_business;
  IF p_to IS NULL OR p_to = v_mode THEN PERFORM public.fn_raise('INVALID_VALUE', 'the business is already in this mode', 'business', l.o_id_business); END IF;
  IF p_to = 'hybrid' AND NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your POS username and password first', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.business_sync SET switch_requested_to = p_to::text, updated_at = pg_catalog.now() WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('switch_requested_to', p_to);
END
$$;
ALTER FUNCTION public.request_mode_switch(public.sync_type) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_mode_switch(public.sync_type) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_mode_switch(public.sync_type) TO authenticated;

-- rpc/go_back_to_cloud.sql
CREATE FUNCTION public.go_back_to_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  UPDATE public.business_sync SET switch_requested_to = NULL, id_local_server = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND switch_requested_to = 'hybrid';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'no switch to hybrid is in progress', 'business_sync', l.o_id_business); END IF;
  UPDATE public.business SET sync_type = 'cloud' WHERE id = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('sync_type', 'cloud');
END
$$;
ALTER FUNCTION public.go_back_to_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.go_back_to_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.go_back_to_cloud() TO authenticated;

-- rpc/switch_step.sql
CREATE FUNCTION public.switch_step(p_step text)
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
  ELSIF p_step = 'hybrid_started' AND v_req = 'hybrid' THEN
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
ALTER FUNCTION public.switch_step(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.switch_step(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.switch_step(text) TO authenticated;

-- apply_sync_batch has an owner of its own (RPC ONLY RULE point 5), allowed to turn triggers off for its own transaction.
-- On a hosted database that does not allow this grant, the push cannot run: test it on the hosted database (design notes,
-- SYNC CREDENTIAL RULE: "During build, test that the function can set session_replication_role").
ALTER FUNCTION public.apply_sync_batch(jsonb) OWNER TO fasolya_sync_apply;
DO $$
BEGIN
  EXECUTE 'GRANT SET ON PARAMETER session_replication_role TO fasolya_sync_apply';
EXCEPTION WHEN insufficient_privilege THEN
  RAISE WARNING 'could not let fasolya_sync_apply set session_replication_role: sync pushes will fail until this is granted';
END $$;
GRANT EXECUTE ON FUNCTION public.fn_raise(text, text, text, bigint), public.log_system_error(bigint, public.error_source, text, text, jsonb,
  public.error_severity, text, bigint, bigint, uuid) TO fasolya_sync_apply;

-- Deletes a local server may push (the SOFT-DELETE RULE's list, plus the summary rows a deleted currency takes with it:
-- with triggers off the cascade does not run on the cloud, so they arrive as their own deletes, ENQUEUE FIRST RULE).
GRANT DELETE ON public.reservation_discount, public.invoice_discount, public.product_img, public.currency, public.product_finish,
  public.shortcut_order, public.menu_printer, public.business_summary, public.business_supplier_summary TO fasolya_sync_apply;
