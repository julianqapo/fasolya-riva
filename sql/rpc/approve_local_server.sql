-- approve_local_server(p_id_local_server uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Pairing (ONE ACTIVE SERVER RULE, SERVER APPROVAL RULE): the owner approves the PC waiting for approval (a staff
--            member asked from it, request_local_server); it becomes the business's one active server and any
--            older one is switched off for good at its next call (SERVER_REPLACED). The app warns first that anything the old
--            server has not sent is lost. The cloud's sync position starts again (last_applied_queue_id = NULL, SYNC POSITION
--            RULE): the new server numbers its queue from 1.
--            NEW SHOP PC TAKES AGAIN (owner, 2026-12-19, 0375; ONLINE PAYMENT GATEWAY RULE point 8): a customer's paid
--            online payment the PC before took (customer_online_payment.taken_at) names the payment row that PC made on
--            its bill (id_reservation_transaction). When that row never reached the cloud, it died with that PC: the mark
--            is taken off here, so the PC approved now is given the payment again (list_online_payments) and puts it on
--            its own bill, or, its bill closed, leaves it for Corrections. A payment whose row arrived, and one taken
--            with no row (Corrections already lists it), stay as they are.
--            Only on a business that works on its shop PC: on the cloud no PC takes payments, so nothing is touched.
--            Why: the cloud hands out only payments not taken, and Corrections lists only payments with no row, so the
--            payment was in no list. Example: Sara pays 18,000 with ZainCash at table 4; the old PC puts it on the bill
--            and tells the cloud, then its disk dies before its sync sent the row. The new PC copied the bill unpaid, the
--            cashier asked Sara for 18,000 again, and no screen showed her payment.
-- INPUTS:    p_id_local_server: the waiting PC's id, as the owner was shown it: the fingerprint of its secret (SHOP PC SECRET
--            RULE). Only the owner, here, ever replaces the one the cloud keeps.
-- OUTPUT:    {...}
-- TABLES:    business_sync (update), business (read), log (insert, cloud mode), customer_online_payment (update: taken_at
--            and id_reservation_transaction emptied, 0375), reservation_transaction (read)
-- LOCKS:     the business lock (fn_staff_login), then the rows: business_sync FOR UPDATE, then the payments it changes
--            (every function that marks, lists or gives back a payment holds the business lock first, so none can cross it)
-- CHECKS:    owner only, from the owner's email login at any time (an email code, 0186; 0313: no longer the last 10 minutes)
--            (EMAIL_LOGIN_NEEDED, OWNER REAUTH RULE: a POS login is refused); p_id_local_server is the PC waiting right now, the
--            one the owner was shown (SERVER_NOT_PENDING: none waits, or a newer request replaced it); not a PC another
--            business already has as its server (SERVER_ELSEWHERE, held by business_sync_id_local_server_key)
-- RECORD:    a Log row with the old and new server in cloud mode; business_sync.server_approved_at always (0048: a
--            hybrid business's Log on the cloud is read-only)
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, EMAIL_LOGIN_NEEDED, SERVER_NOT_PENDING, SERVER_ELSEWHERE

CREATE FUNCTION public.approve_local_server(p_id_local_server uuid)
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
