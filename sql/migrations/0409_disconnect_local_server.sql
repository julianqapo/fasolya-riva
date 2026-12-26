-- 0409_disconnect_local_server
-- RUNS ON: cloud
--
-- WHAT:    disconnect_local_server: the owner disconnects the business's active shop PC from the cloud
--          (business_sync.id_local_server set to NULL, with its reported status and version cleared), leaving a Log row.
--          Allowed only in cloud mode with no switch in progress; needs the owner's email login (OWNER REAUTH RULE).
-- WHY:     Before this, there was no way to unpair a shop PC without approving another PC or uninstalling it: an owner
--          who stopped using a printer PC, moved back from hybrid to cloud, or sold the PC had no way to cut it off.
--          Example: Riva sells her old shop PC after moving back to the cloud; she taps Disconnect in Settings and that
--          PC immediately loses access to her business.
-- MATCHES: sql/rpc/disconnect_local_server.sql, sql/tables/business_sync.sql, sql/triggers/fn_business_sync_server_guard.sql;
--          sql/RULES.md SERVER APPROVAL RULE, OWNER REAUTH RULE

-- rpc/disconnect_local_server.sql
CREATE FUNCTION public.disconnect_local_server()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE; v_sync_type public.sync_type;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time; never the POS login

  SELECT sync_type INTO v_sync_type FROM public.business WHERE id = l.o_id_business;
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  IF v_sync_type <> 'cloud' OR s.switch_requested_to IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'move the business to the cloud before disconnecting the shop PC', 'business_sync', l.o_id_business);
  END IF;
  IF s.id_local_server IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no shop PC is connected to this business', 'business_sync', l.o_id_business);
  END IF;

  UPDATE public.business_sync
     SET id_local_server = NULL, server_approved_at = NULL, last_applied_queue_id = NULL,
         copy_rows = NULL, copy_total = NULL, copy_reported_at = NULL,
         unsent_count = NULL, unsent_reported_at = NULL,
         photos_fetched = NULL, photos_to_fetch = NULL, photos_sent = NULL, photos_to_send = NULL, photos_reported_at = NULL,
         server_version = NULL, server_version_at = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;

  PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
    pg_catalog.jsonb_build_object('disconnected_local_server', s.id_local_server), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('disconnected', s.id_local_server);
END
$$;
ALTER FUNCTION public.disconnect_local_server() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.disconnect_local_server() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.disconnect_local_server() TO authenticated;
