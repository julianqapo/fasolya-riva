-- 0375_new_shop_pc_takes_payments_again
--
-- RUNS ON: cloud
-- WHAT:    approve_local_server: when the owner approves a shop PC, every paid online payment marked taken
--          (customer_online_payment.taken_at) whose payment row (id_reservation_transaction) is not on the cloud has its
--          mark and its row number emptied, in the same transaction. The PC approved now is then given it again
--          (list_online_payments) and puts it on its own bill within 20 seconds, or, its bill closed or not there, marks
--          it taken with no row, and Corrections lists it to give back.
-- WHY:     A shop PC puts a customer's online payment on its bill, tells the cloud it took it, and its sync sends the
--          payment row a moment later. A PC that died in between took the row with it. The cloud still said "taken", so
--          the new PC was never given the payment; Corrections lists only payments with no row, so it was not there
--          either; and once the new PC gave the same number to another payment row, the cloud counted the lost one as on
--          a bill. Example: Sara pays 18,000 IQD with ZainCash at table 4; the old PC takes it and its disk dies. The new
--          PC has table 4 unpaid, the cashier asks Sara for 18,000 again, and no screen shows the money she paid.
-- SAFE:    Only payments whose row is missing are touched: a row that arrived keeps its payment, and a payment taken with
--          no row stays on Corrections. The PC before can never send the row afterwards: from this transaction on the
--          cloud refuses its every call (SERVER_REPLACED), and both hold the business lock. An approval always names
--          another PC than the active one (request_local_server refuses the active PC), and the new PC starts from the
--          cloud's copy, which has no such row, so nothing is put on a bill twice. Only a business that works on its
--          shop PC is touched: on the cloud no PC takes payments. No table and no input changes.
-- MATCHES: sql/rpc/approve_local_server.sql
-- TESTS:   sql_test/attack/116_new_pc_takes_payments_again.sql

-- sql/rpc/approve_local_server.sql
CREATE OR REPLACE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old_server uuid; v_pending uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  SELECT id_local_server, pending_local_server INTO v_old_server, v_pending FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  -- SERVER APPROVAL RULE: only the PC that is waiting, and the one the owner saw (a newer request replaced it otherwise)
  IF p_id_local_server IS NULL OR p_id_local_server IS DISTINCT FROM v_pending THEN
    PERFORM public.fn_raise('SERVER_NOT_PENDING', 'this PC is not the one waiting for approval', 'business_sync', l.o_id_business);
  END IF;
  BEGIN
    UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), last_applied_queue_id = NULL,
           pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('SERVER_ELSEWHERE', 'this PC is already another business''s server', 'business_sync', l.o_id_business);
  END;
  -- the record (0048): a Log row where the cloud's Log takes writes (cloud mode); server_approved_at always
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('id_local_server', pg_catalog.jsonb_build_object('old_value', v_old_server, 'new_value', p_id_local_server)), l.o_id_staff, NULL);
  ELSE
    -- NEW SHOP PC TAKES AGAIN (0375), a business on its shop PC only: a payment the PC before took, whose payment row never
    -- reached the cloud, is given back to the list, so the PC approved now takes it. Its row arrived, or it was taken with
    -- no row: untouched
    UPDATE public.customer_online_payment p
       SET taken_at = NULL, id_reservation_transaction = NULL, updated_at = pg_catalog.now()
     WHERE p.id_business = l.o_id_business AND p.status = 'paid' AND p.taken_at IS NOT NULL AND p.id_reservation_transaction IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction t
                        WHERE t.id_business = p.id_business AND t.id = p.id_reservation_transaction);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;
ALTER FUNCTION public.approve_local_server(uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_local_server(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_local_server(uuid) TO authenticated;
