-- 0185_apply_bill_request
--
-- RUNS ON: local
-- WHAT:    apply_bill_request: the shop PC program marks a bill "Wants bill" on its own database when a customer asked in the
--          app (read from the cloud: list_bill_requests, 0184).
-- WHY:     The waiter's Floor reads the shop PC's database, and the customer's ask was only on the cloud. Example: Sara at
--          Riva's table 3 asks for the bill in the app; table 3 lights "Wants bill" on every tablet a few seconds later.
-- MATCHES: sql/rpc/apply_bill_request.sql
CREATE FUNCTION public.apply_bill_request(p_id_business bigint, p_id_reservation bigint, p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closed boolean;
BEGIN
  IF p_requested_at IS NULL OR p_requested_at > pg_catalog.now() + interval '5 minutes' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'when the customer asked for the bill', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_found'); END IF;
  IF v_closed THEN RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'closed'); END IF;
  IF EXISTS (SELECT 1 FROM public.log g WHERE g.id_business = p_id_business AND g.table_name = 'reservation' AND g.record_id = p_id_reservation
               AND g.details ->> 'bill_requested' = 'false' AND g.created_at > p_requested_at) THEN
    RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'cleared_after');
  END IF;
  -- already lit: nothing to write (and nothing to send to the cloud again); the first ask's time stays
  UPDATE public.reservation SET bill_requested_at = LEAST(p_requested_at, pg_catalog.now()), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_reservation AND bill_requested_at IS NULL;
  RETURN pg_catalog.jsonb_build_object('applied', true);
END
$$;
ALTER FUNCTION public.apply_bill_request(bigint, bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_bill_request(bigint, bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_bill_request(bigint, bigint, timestamptz) TO fasolya_local_server;
