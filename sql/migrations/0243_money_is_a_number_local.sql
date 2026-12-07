-- 0243_money_is_a_number_local
--
-- RUNS ON: local
-- WHAT:    MONEY IS A NUMBER RULE (owner, 2026-12-06): money is saved as the number people type, numeric(19,3), never in
--          a currency's smallest unit; a currency has no decimal places any more. Rounding to 3 digits happens only when
--          one currency is converted into another (fn_to_base, fn_from_base), and the caps that keep a payment from going
--          past what is left step by 0.01 of the paying currency (CENT STEP RULE). An amount typed with more than 3 digits
--          after the point is refused (AMOUNT_DECIMALS), never rounded by the column without a word.
--          This part, on the shop PC: the local-only functions stop sending decimal places and read numbers.
-- WHY:     The owner had to know and type each currency's decimal places, and the apps had to scale every amount by them;
--          a wrong number made every amount the wrong size, and the scaling kept coming back as bugs (a receipt printed
--          4550 for $45.50). Example: the owner types "1.5 USD = 1,950 IQD"; the app saves 1.5 and 1,950 as they are.
-- SAFE:    Owner's exceptions, 2026-12-06, before launch: a column changes type, currency.decimal_places is removed and
--          function inputs change (Database rules 1; Going back). No real business exists yet; the development database's
--          saved amounts are divided by their currency's unit, once, here (nothing saved changes here).
-- MATCHES: sql/rpc/list_unsent_changes.sql, sql/triggers/fn_reservation_transaction_debt_join_local.sql

-- rpc/list_unsent_changes.sql
CREATE OR REPLACE FUNCTION public.list_unsent_changes()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_biz bigint; v_staff bigint; s record; v_all boolean; v_out jsonb;
BEGIN
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  v_staff := NULLIF(v_claims ->> 'id_staff', '')::bigint;
  IF v_biz IS NULL OR v_staff IS NULL THEN PERFORM public.fn_raise('NO_PERMISSION', 'not a staff login', NULL, NULL); END IF;
  SELECT is_admin, is_active, is_deleted, login_valid_from INTO s FROM public.staff WHERE id_business = v_biz AND id = v_staff;
  IF NOT FOUND OR NOT s.is_active OR s.is_deleted THEN
    PERFORM public.fn_raise('STAFF_INACTIVE', pg_catalog.format('staff %s.%s is not active', v_biz, v_staff), 'staff', v_staff);
  END IF;
  IF public.fn_staff_token_stale(s.login_valid_from) THEN
    PERFORM public.fn_raise('LOGIN_AGAIN', 'your login changed or expired: log in again', 'staff', v_staff);
  END IF;
  IF NOT COALESCE((SELECT is_replaced FROM public.business_sync WHERE id_business = v_biz), false) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'only on a switched-off shop PC: here the changes are still being sent', 'business_sync', v_biz);
  END IF;
  v_all := s.is_admin OR public.fn_has_permission(v_biz, v_staff, 'view_reports');   -- LOG READ RULE

  WITH e AS (
    SELECT g.id, g.table_name, g.record_id, g.action, g.details, g.id_staff, st.username, COALESCE(st.is_admin, false) AS is_owner, g.created_at,
           CASE g.table_name
             WHEN 'reservation' THEN g.record_id
             WHEN 'reservation_order' THEN (SELECT x.id_reservation FROM public.reservation_order x WHERE x.id_business = v_biz AND x.id = g.record_id)
             WHEN 'reservation_transaction' THEN (SELECT x.id_reservation FROM public.reservation_transaction x WHERE x.id_business = v_biz AND x.id = g.record_id)
             WHEN 'reservation_discount' THEN (SELECT x.id_reservation FROM public.reservation_discount x WHERE x.id_business = v_biz AND x.id = g.record_id)
           END AS bill,
           CASE WHEN g.table_name = 'reservation_order' THEN (SELECT p.name FROM public.reservation_order x JOIN public.product p
                  ON p.id_business = x.id_business AND p.id = x.id_product WHERE x.id_business = v_biz AND x.id = g.record_id) END AS product,
           (SELECT pg_catalog.jsonb_build_object('code', c.code) FROM public.currency c
             WHERE c.id_business = v_biz AND (c.id = NULLIF(g.details ->> 'id_currency', '')::bigint
                                              OR (g.details ->> 'id_currency' IS NULL AND c.is_base)) LIMIT 1) AS currency
      FROM public.sync_queue q
      JOIN public.log g ON g.id_business = q.id_business AND g.id = q.record_id
      LEFT JOIN public.staff st ON st.id_business = g.id_business AND st.id = g.id_staff
     WHERE q.id_business = v_biz AND q.table_name = 'log' AND q.status <> 'completed'
       AND (v_all OR g.id_staff = v_staff)
  ), c AS (   -- one card per bill, one per other action (its own Log id)
    SELECT COALESCE('b' || e.bill, 'g' || e.id) AS card, e.bill, pg_catalog.min(e.created_at) AS first_at,
           pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'table_name', e.table_name, 'record_id', e.record_id,
             'action', e.action, 'details', e.details, 'id_staff', e.id_staff, 'username', e.username, 'is_owner', e.is_owner,
             'created_at', e.created_at, 'product', e.product, 'currency', e.currency) ORDER BY e.created_at, e.id) AS entries
      FROM e GROUP BY 1, 2
  )
  SELECT pg_catalog.jsonb_build_object('total', (SELECT pg_catalog.count(*) FROM e),
    'cards', COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', c.bill, 'place', pl.number, 'order_type', r.order_type,
      'opened_at', r.created_at, 'entries', c.entries) ORDER BY c.first_at, c.card), '[]'::jsonb))
    INTO v_out
    FROM c
    LEFT JOIN public.reservation r ON r.id_business = v_biz AND r.id = c.bill
    LEFT JOIN public.place pl ON pl.id_business = v_biz AND pl.id = r.id_place;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_unsent_changes() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_unsent_changes() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_unsent_changes() TO authenticated;

-- triggers/fn_reservation_transaction_debt_join_local.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_debt_join_local()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v jsonb;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NULL THEN
    IF NEW.id_debt_request IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt goes only on the account of the customer who confirmed it', 'debt_request', NEW.id_debt_request);
    END IF;
    RETURN NEW;
  END IF;
  -- a customer with the app owes only what they confirmed (DEBT CONFIRMED FIRST RULE, 0235)
  IF NEW.id_debt_request IS NULL THEN
    PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: they confirm the debt first', 'business_customer', NEW.id_business_customer);
  END IF;
  v := public.fn_debt_request_read(NEW.id_business, NEW.id_reservation, NEW.id_debt_request);
  IF v IS NULL OR (v ->> 'id_customer')::uuid IS DISTINCT FROM v_app THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt request for this customer on this bill', 'debt_request', NEW.id_debt_request);
  END IF;
  IF v ->> 'status' IS DISTINCT FROM 'confirmed' THEN
    PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt', 'debt_request', NEW.id_debt_request);
  END IF;
  IF (v ->> 'amount')::numeric IS DISTINCT FROM NEW.amount
     OR NOT EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business AND id = NEW.id_currency AND is_base) THEN
    PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', 'the customer confirmed another amount', 'debt_request', NEW.id_debt_request);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join_local() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join_local() FROM PUBLIC;
