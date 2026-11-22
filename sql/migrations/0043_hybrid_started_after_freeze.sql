-- 0043_hybrid_started_after_freeze
--
-- RUNS ON: cloud
-- WHAT:    switch_step('hybrid_started') is refused (INVALID_VALUE) until 'freeze_for_hybrid' has frozen the cloud.
-- WHY:     SWITCH FROM CLOUD TO HYBRID: during the switch the business stops taking any action until it is complete
--          (owner, 2026-11-22). Before, step 3 cleared the request even when step 2 never ran. Example: a fault in the
--          server program skips step 2; the shop's PC starts taking orders while restaurant.fasolya.com still takes
--          them on the cloud, and two sets of sales must be merged by hand. Found by sql_test/attack/10 (Q02).
-- MATCHES: sql/rpc/switch_step.sql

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
