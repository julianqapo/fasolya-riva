-- 0300_online_payments_shop_pc_cloud
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 7, the cloud's part: a hybrid business's shop PC takes the online payments
--          customers paid on the cloud. customer_online_payment gets taken_at (the shop PC took it; CHECK: only on a paid
--          payment); list_online_payments lists the paid payments the active shop PC has not taken (a cloud business: none);
--          mark_online_payments_taken marks them taken, with the payment row the shop PC made on its bill or none when the
--          bill was closed or not there.
-- WHY:     A customer's online payment was saved paid on the cloud, but a hybrid business's bill lives on its shop PC, so
--          the cashier never saw it and could take the money a second time. Example: Riva (hybrid); Sara pays 18,000 IQD
--          with ZainCash at table 4; the cashier still saw 18,000 to pay (owner, 2026-12-13: "build the fetch").
-- SAFE:    A new column, empty on every row, so its CHECK holds on every saved row (added NOT VALID, then validated). Two new
--          functions; nothing else changes. Cloud only: the table is cloud only.
-- MATCHES: sql/tables/customer_online_payment.sql; sql/rpc/list_online_payments.sql; sql/rpc/mark_online_payments_taken.sql;
--          sql/RULES.md ONLINE PAYMENT GATEWAY RULE

ALTER TABLE public.customer_online_payment ADD COLUMN taken_at timestamptz NULL;
ALTER TABLE public.customer_online_payment ADD CONSTRAINT customer_online_payment_taken_check
  CHECK (taken_at IS NULL OR status IN ('paid', 'refunded')) NOT VALID;
ALTER TABLE public.customer_online_payment VALIDATE CONSTRAINT customer_online_payment_taken_check;

-- rpc/list_online_payments.sql
CREATE FUNCTION public.list_online_payments()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v jsonb;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    RETURN '[]'::jsonb;
  END IF;
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', x.id, 'id_reservation', x.id_reservation,
           'amount', x.amount, 'id_currency', x.id_currency, 'provider', x.provider) ORDER BY x.paid_at, x.id), '[]'::jsonb) INTO v
    FROM (SELECT p.id, p.id_reservation, p.amount, p.id_currency, g.provider, p.paid_at
            FROM public.customer_online_payment p
            JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
           WHERE p.id_business = v_biz AND p.status = 'paid' AND p.id_reservation_transaction IS NULL AND p.taken_at IS NULL
           ORDER BY p.paid_at, p.id LIMIT 200) x;
  RETURN v;
END
$$;
ALTER FUNCTION public.list_online_payments() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_online_payments() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_online_payments() TO authenticated;

-- rpc/mark_online_payments_taken.sql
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
