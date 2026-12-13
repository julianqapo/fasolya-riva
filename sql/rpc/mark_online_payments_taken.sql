-- mark_online_payments_taken(p_items jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 7 (0300): the hybrid shop PC took these paid online payments
--            (list_online_payments) and put each on its own bill (apply_online_payment). Each is marked taken, with the
--            payment row it made there, or with none when its bill was already closed or is not on the PC (the payment stays
--            paid with no bill row, and staff give it back from Corrections, as on a cloud business: point 10, 0303). Only a payment still paid and not taken is
--            marked (compare-and-set), so a second mark changes nothing.
--            Why the shop PC's row id: the cloud then shows the same "on the bill" for both modes (get_my_bill), and the
--            row itself reaches the cloud with the next sync.
-- INPUTS:    p_items  [{"id": the payment, "id_reservation_transaction": the payment row on the shop PC's bill, or null}],
--            at most 200
-- OUTPUT:    {"marked": how many}
-- TABLES:    customer_online_payment (update taken_at, id_reservation_transaction)
-- LOCKS:     the business lock (fn_server_login); each payment by its one compare-and-set UPDATE
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a list of {id, id_reservation_transaction},
--            at most 200 (INVALID_VALUE); only this business's payments
-- CALLED BY: the shop PC program (shop-pc/server/src/cloud/online-payments.ts), with its device token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row: the
--            shop PC's own note of what it took; the payment row it made is the bill's record (P10 list).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, INVALID_VALUE

CREATE FUNCTION public.mark_online_payments_taken(p_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) > 200
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
                 WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(pg_catalog.jsonb_typeof(e -> 'id'), '') <> 'number'
                    OR (e ->> 'id') !~ '^[0-9]{1,18}$'
                    OR COALESCE(pg_catalog.jsonb_typeof(e -> 'id_reservation_transaction'), '') NOT IN ('number', 'null')
                    OR (pg_catalog.jsonb_typeof(e -> 'id_reservation_transaction') = 'number'
                        AND (e ->> 'id_reservation_transaction') !~ '^[0-9]{1,18}$')) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a list of {id, id_reservation_transaction}, at most 200', 'customer_online_payment', NULL);
  END IF;
  UPDATE public.customer_online_payment p
     SET taken_at = pg_catalog.now(), id_reservation_transaction = (e ->> 'id_reservation_transaction')::bigint, updated_at = pg_catalog.now()
    FROM pg_catalog.jsonb_array_elements(p_items) e
   WHERE p.id_business = v_biz AND p.id = (e ->> 'id')::bigint
     AND p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_online_payments_taken(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_online_payments_taken(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_online_payments_taken(jsonb) TO authenticated;
