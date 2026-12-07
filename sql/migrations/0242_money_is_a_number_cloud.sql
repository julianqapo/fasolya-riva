-- 0242_money_is_a_number_cloud
--
-- RUNS ON: cloud
-- WHAT:    MONEY IS A NUMBER RULE (owner, 2026-12-06): money is saved as the number people type, numeric(19,3), never in
--          a currency's smallest unit; a currency has no decimal places any more. Rounding to 3 digits happens only when
--          one currency is converted into another (fn_to_base, fn_from_base), and the caps that keep a payment from going
--          past what is left step by 0.01 of the paying currency (CENT STEP RULE). An amount typed with more than 3 digits
--          after the point is refused (AMOUNT_DECIMALS), never rounded by the column without a word.
--          This part, on the cloud: debt_request.amount and reservation_order_pending.price_shown become numbers; the
--          cloud-only functions stop sending decimal places and take numbers (register_business has no decimal places).
--          It runs before 0244, which removes currency.decimal_places that this conversion still reads.
-- WHY:     The owner had to know and type each currency's decimal places, and the apps had to scale every amount by them;
--          a wrong number made every amount the wrong size, and the scaling kept coming back as bugs (a receipt printed
--          4550 for $45.50). Example: the owner types "1.5 USD = 1,950 IQD"; the app saves 1.5 and 1,950 as they are.
-- SAFE:    Owner's exceptions, 2026-12-06, before launch: a column changes type, currency.decimal_places is removed and
--          function inputs change (Database rules 1; Going back). No real business exists yet; the development database's
--          saved amounts are divided by their currency's unit, once, here (the cloud-only tables).
-- MATCHES: sql/tables/debt_request.sql, sql/tables/reservation_order_pending.sql, sql/rpc/ask_debt.sql,
--          sql/rpc/ask_debt_server.sql, sql/rpc/fn_ask_debt.sql, sql/rpc/get_business.sql,
--          sql/rpc/list_my_debt_requests.sql, sql/rpc/list_my_debts.sql, sql/rpc/list_my_orders.sql,
--          sql/rpc/list_my_visits.sql, sql/rpc/push_batch.sql, sql/rpc/register_business.sql,
--          sql/triggers/fn_reservation_transaction_debt_join.sql

-- the size of one smallest unit of a currency as it was saved before this migration (10 ^ its decimal places), used once
-- to turn every saved amount into its plain number: 15,000 IQD stays 15,000, 5,000 USD cents becomes 50.00
CREATE OR REPLACE FUNCTION pg_temp.unit(p_biz bigint, p_cur bigint) RETURNS numeric LANGUAGE sql STABLE
AS $$ SELECT pg_catalog.power(10::numeric, c.decimal_places) FROM public.currency c WHERE c.id_business = p_biz AND c.id = p_cur $$;
CREATE OR REPLACE FUNCTION pg_temp.base_unit(p_biz bigint) RETURNS numeric LANGUAGE sql STABLE
AS $$ SELECT pg_catalog.power(10::numeric, c.decimal_places) FROM public.currency c WHERE c.id_business = p_biz AND c.is_base $$;

-- tables: every money column becomes numeric(19,3) (the files in sql/tables/). A column named in a trigger's WHEN clause
-- cannot change its type, so those triggers are kept as they are written now, dropped, and made again from that text.
CREATE TEMP TABLE money_trigger ON COMMIT DROP AS
SELECT DISTINCT t.tgname, t.tgrelid::regclass::text AS tbl, pg_catalog.pg_get_triggerdef(t.oid) AS def, t.tgenabled
  FROM pg_catalog.pg_trigger t
  JOIN pg_catalog.pg_depend d ON d.classid = 'pg_catalog.pg_trigger'::regclass AND d.objid = t.oid AND d.refclassid = 'pg_catalog.pg_class'::regclass
  JOIN pg_catalog.pg_class c ON c.oid = d.refobjid
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'public'
  JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum = d.refobjsubid
 WHERE (c.relname, a.attname) IN (('debt_request', 'amount'), ('reservation_order_pending', 'price_shown'));
DO $$
DECLARE t record;
BEGIN
  FOR t IN SELECT * FROM money_trigger LOOP
    EXECUTE pg_catalog.format('DROP TRIGGER %I ON %s', t.tgname, t.tbl);
  END LOOP;
END $$;
ALTER TABLE public.debt_request ALTER COLUMN amount TYPE numeric(19,3);
ALTER TABLE public.reservation_order_pending ALTER COLUMN price_shown TYPE numeric(19,3);

-- every saved amount becomes its plain number, with the table's own triggers off: nothing else changes (no Log row,
-- no sync row: each server converts its own copy in this same migration)
ALTER TABLE public.debt_request DISABLE TRIGGER USER;
UPDATE public.debt_request SET amount = amount / pg_temp.base_unit(id_business);
ALTER TABLE public.debt_request ENABLE TRIGGER USER;
ALTER TABLE public.reservation_order_pending DISABLE TRIGGER USER;
UPDATE public.reservation_order_pending SET price_shown = price_shown / pg_temp.base_unit(id_business);
ALTER TABLE public.reservation_order_pending ENABLE TRIGGER USER;

DO $$
DECLARE t record;
BEGIN
  FOR t IN SELECT * FROM money_trigger LOOP
    EXECUTE t.def;
    IF t.tgenabled = 'A' THEN EXECUTE pg_catalog.format('ALTER TABLE %s ENABLE ALWAYS TRIGGER %I', t.tbl, t.tgname); END IF;
  END LOOP;
END $$;

-- rpc/ask_debt.sql
DROP FUNCTION public.ask_debt(bigint, bigint);
CREATE FUNCTION public.ask_debt(p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) = 'hybrid' THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY', 'at the business, ask on the shop PC''s address', 'business', l.o_id_business);
  END IF;
  v := public.fn_ask_debt(l.o_id_business, l.o_id_staff, p_id_join_table, p_amount);
  PERFORM public.fn_log(l.o_id_business, 'debt_request', (v ->> 'id')::bigint, 'insert',
    pg_catalog.jsonb_build_object('id_join_table', p_id_join_table, 'amount', p_amount), l.o_id_staff, NULL);
  RETURN v;
END
$$;
ALTER FUNCTION public.ask_debt(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_debt(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_debt(bigint, numeric) TO authenticated;

-- rpc/ask_debt_server.sql
DROP FUNCTION public.ask_debt_server(bigint, bigint, bigint);
CREATE FUNCTION public.ask_debt_server(p_id_staff bigint, p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s record;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  SELECT is_active, is_deleted INTO s FROM public.staff WHERE id_business = v_biz AND id = p_id_staff;
  IF NOT FOUND OR s.is_deleted THEN PERFORM public.fn_raise('NOT_FOUND', 'no such staff member on the cloud yet', 'staff', p_id_staff); END IF;
  IF NOT s.is_active THEN PERFORM public.fn_raise('STAFF_INACTIVE', 'this staff member is switched off', 'staff', p_id_staff); END IF;
  RETURN public.fn_ask_debt(v_biz, p_id_staff, p_id_join_table, p_amount);
END
$$;
ALTER FUNCTION public.ask_debt_server(bigint, bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_debt_server(bigint, bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_debt_server(bigint, bigint, numeric) TO authenticated;

-- rpc/fn_ask_debt.sql
DROP FUNCTION public.fn_ask_debt(bigint, bigint, bigint, bigint);
CREATE FUNCTION public.fn_ask_debt(p_id_business bigint, p_id_staff bigint, p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j public.join_table%ROWTYPE; v_closed boolean; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'how much is the debt', 'join_table', p_id_join_table); END IF;
  IF p_amount < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a debt is more than 0', 'join_table', p_id_join_table); END IF;
  PERFORM public.fn_check_amount(p_amount, 'join_table', p_id_join_table);
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such guest at this business', 'join_table', p_id_join_table); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = j.id_reservation FOR UPDATE;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'reservation', j.id_reservation); END IF;
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;   -- read again under the bill
  IF j.is_discharged THEN PERFORM public.fn_raise('CUSTOMER_LEFT', 'this guest left the table', 'join_table', p_id_join_table); END IF;
  IF EXISTS (SELECT 1 FROM public.debt_request WHERE id_business = p_id_business AND id_join_table = p_id_join_table
               AND status IN ('pending', 'confirmed')) THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ASKED', 'this guest already has a debt asked: remove it to ask another amount', 'join_table', p_id_join_table);
  END IF;
  INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount)
  VALUES (p_id_business, p_id_join_table, p_id_staff, p_amount) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.fn_ask_debt(bigint, bigint, bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_ask_debt(bigint, bigint, bigint, numeric) FROM PUBLIC;

-- rpc/get_business.sql
CREATE OR REPLACE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in may look at a business by its link; any signed-in
  -- login must be a customer (a POS staff login or the shop PC is still refused)
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'anon' THEN v_me := public.fn_customer_login(); END IF;

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false),
                                            'location', public.fn_business_location_json(b.id),
                                            'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol) FROM public.currency c WHERE c.id_business = b.id AND c.is_base))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated, anon;

-- rpc/list_my_debt_requests.sql
CREATE OR REPLACE FUNCTION public.list_my_debt_requests()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid := public.fn_customer_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', d.id_business, 'id', d.id, 'business', b.name,
                     'slug', b.organization_slug, 'amount', d.amount, 'currency', cu.code, 'asked_at', d.created_at)
                     ORDER BY d.created_at, d.id)
                     FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                     JOIN public.business b ON b.id = d.id_business
                     JOIN public.currency cu ON cu.id_business = d.id_business AND cu.is_base
                    WHERE j.id_customer = v_me AND d.status = 'pending' AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_debt_requests() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debt_requests() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debt_requests() TO authenticated;

-- rpc/list_my_debts.sql
CREATE OR REPLACE FUNCTION public.list_my_debts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_business', d.id_business, 'business_name', b.name,
             'id_reservation', t.id_reservation, 'amount', t.amount_in_base_currency,
             'still_owed', public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer),
             'currency', pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol), 'status', d.status, 'created_at', d.created_at, 'answered_at', d.answered_at)
             ORDER BY d.created_at DESC, d.id DESC)
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
      JOIN public.business b ON b.id = d.id_business
      JOIN public.currency c ON c.id_business = d.id_business AND c.is_base
     WHERE d.id_customer = v_me AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);   -- only this account's (0082)
END
$$;
ALTER FUNCTION public.list_my_debts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debts() TO authenticated;

-- rpc/list_my_orders.sql
CREATE OR REPLACE FUNCTION public.list_my_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_since timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  v_since := public.fn_rls_customer_since();   -- only this account's (0082)

  RETURN pg_catalog.jsonb_build_object(
    'waiting', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', o.id_business, 'order_group', o.order_group, 'id', o.id,
       'id_product', o.id_product, 'quantity', o.quantity, 'status', o.status, 'rejected_reason', o.rejected_reason, 'is_gift_wish', o.is_gift_wish,
       'product', p.name, 'price_shown', o.price_shown, 'note', o.note, 'order_type', o.order_type, 'created_at', o.created_at,
       'gifted', o.id_customer_gifter IS NOT NULL, 'gifter_table', COALESCE(gp.characters, '') || gp.number) ORDER BY o.id DESC)
       FROM public.reservation_order_pending o
       LEFT JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
       -- the giver's table (0152): their bill, then its place, both of this business
       LEFT JOIN public.reservation gr ON gr.id_business = o.id_business AND gr.id = o.id_reservation_gifter
       LEFT JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
       WHERE o.id_customer = v_me AND o.created_at > pg_catalog.now() - interval '30 days' AND o.created_at >= v_since), '[]'::jsonb),
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', t.id_business, 'id', t.id, 'order_type', t.order_type,
       'status', t.status, 'id_reservation', t.id_reservation, 'created_at', r.created_at, 'final_total', r.final_total,
       -- the waiting order it was (0215): the app follows one order through its approval by it. Only the customer's own.
       'order_group', (SELECT w.order_group FROM public.reservation_order x
                         JOIN public.reservation_order_pending w ON w.id_business = x.id_business AND w.id = x.id_reservation_order_pending
                        WHERE x.id_business = r.id_business AND x.id_reservation = r.id AND w.id_customer = v_me ORDER BY x.id LIMIT 1),
       -- each dish with its note for the kitchen (0189): the customer still sees "no onions" once the place accepted the order
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell, 'note', x.note))
          FROM (SELECT id_product, price_sell, note, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted GROUP BY id_product, price_sell, note) x
          JOIN public.product p ON p.id_business = r.id_business AND p.id = x.id_product), '[]'::jsonb)) ORDER BY t.id DESC)
       FROM public.customer_order_tracking t
       JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
      WHERE t.id_customer = v_me AND r.created_at >= v_since), '[]'::jsonb),
    -- every place these orders are at, once: its link, name and base currency (0147), so the app shows "Riva · Preparing"
    'businesses', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', b.id, 'slug', b.organization_slug, 'name', b.name,
       'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol)
                      FROM public.currency c WHERE c.id_business = b.id AND c.is_base)))
       FROM public.business b WHERE b.id IN (
         SELECT id_business FROM public.reservation_order_pending WHERE id_customer = v_me AND created_at > pg_catalog.now() - interval '30 days' AND created_at >= v_since
         UNION SELECT t.id_business FROM public.customer_order_tracking t JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
                WHERE t.id_customer = v_me AND r.created_at >= v_since)), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.list_my_orders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_orders() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_orders() TO authenticated;

-- rpc/list_my_visits.sql
CREATE OR REPLACE FUNCTION public.list_my_visits(p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_since timestamptz; v_out jsonb;
BEGIN
  v_me := public.fn_customer_login();
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 10000 THEN PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 10,000', NULL, NULL); END IF;
  v_since := public.fn_rls_customer_since();

  WITH mine AS (   -- every bill this customer was on, once
    SELECT id_business, id_reservation FROM public.join_table WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.reservation_order WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.customer_order_tracking WHERE id_customer = v_me
  ), closed AS (
    SELECT r.*, pg_catalog.row_number() OVER (ORDER BY r.discharged_at DESC, r.id_business, r.id) AS n
      FROM mine m JOIN public.reservation r ON r.id_business = m.id_business AND r.id = m.id_reservation
     WHERE r.is_discharged AND r.created_at >= v_since
  )
  SELECT pg_catalog.jsonb_build_object(
    'visits', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', b.id, 'slug', b.organization_slug, 'name', b.name,
       'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol)
                      FROM public.currency c WHERE c.id_business = b.id AND c.is_base),
       'id_reservation', v.id, 'closed_at', v.discharged_at, 'order_type', v.order_type, 'final_total', v.final_total,
       'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = v.id_business AND pl.id = v.id_place),
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell))
          FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = v.id_business AND id_reservation = v.id AND NOT is_deleted GROUP BY id_product, price_sell) x
          JOIN public.product p ON p.id_business = v.id_business AND p.id = x.id_product), '[]'::jsonb)) ORDER BY v.n)
       FROM closed v JOIN public.business b ON b.id = v.id_business WHERE v.n > p_offset AND v.n <= p_offset + 20), '[]'::jsonb),
    'has_more', EXISTS (SELECT 1 FROM closed WHERE n > p_offset + 20))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_my_visits(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_visits(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_visits(integer) TO authenticated;

-- rpc/push_batch.sql
CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch holds 1 to 100', NULL, NULL); END IF;
  WITH taken AS (
    UPDATE public.push_outbox o SET claimed_at = pg_catalog.now()
      FROM (SELECT id_business, id FROM public.push_outbox
             WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
               AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')
             ORDER BY created_at LIMIT p_limit FOR UPDATE SKIP LOCKED) w
     WHERE o.id_business = w.id_business AND o.id = w.id
    RETURNING o.*)
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_business', t.id_business, 'id', t.id, 'event', t.event, 'audience', t.audience,
      'data', pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object('business', b.name) || CASE t.event
        WHEN 'online_order' THEN (SELECT pg_catalog.jsonb_build_object('order_type', p.order_type, 'lines', COUNT(*) OVER ())
                                    FROM public.reservation_order_pending p WHERE p.id_business = t.id_business AND p.order_group::text = t.ref LIMIT 1)
        WHEN 'order_done' THEN (SELECT pg_catalog.jsonb_build_object('bill', c.id_reservation, 'order_type', c.order_type)
                                  FROM public.order_status s JOIN public.customer_order_tracking c ON c.id_business = s.id_business AND c.id = s.id_customer_order_tracking
                                 WHERE s.id_business = t.id_business AND s.id::text = t.ref)
        WHEN 'order_cancelled' THEN (SELECT pg_catalog.jsonb_build_object('bill', c.id_reservation, 'order_type', c.order_type, 'reason', s.cancel_reason)
                                  FROM public.order_status s JOIN public.customer_order_tracking c ON c.id_business = s.id_business AND c.id = s.id_customer_order_tracking
                                 WHERE s.id_business = t.id_business AND s.id::text = t.ref)
        WHEN 'debt_question' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation, 'amount', rt.amount, 'currency', cu.code)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                  JOIN public.currency cu ON cu.id_business = rt.id_business AND cu.id = rt.id_currency
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_request' THEN (SELECT pg_catalog.jsonb_build_object('amount', d.amount, 'currency', cu.code)
                                  FROM public.debt_request d JOIN public.currency cu ON cu.id_business = d.id_business AND cu.is_base
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_denied' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        ELSE pg_catalog.jsonb_build_object('days', pg_catalog.split_part(t.ref, '/', 2)::integer)
      END),
      'devices', COALESCE(CASE WHEN t.audience = 'customer' THEN
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', cs.endpoint, 'p256dh', cs.p256dh, 'auth', cs.auth_secret, 'language', cs.language))
             FROM public.customer_push_subscription cs WHERE cs.id_customer = t.id_customer)
        ELSE
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', ss.endpoint, 'p256dh', ss.p256dh, 'auth', ss.auth_secret, 'language', ss.language))
             FROM public.staff_push_subscription ss JOIN public.staff st ON st.id_business = ss.id_business AND st.id = ss.id_staff
            WHERE ss.id_business = t.id_business AND st.is_active AND NOT st.is_deleted
              AND (st.is_admin OR (t.audience = 'staff' AND CASE t.event
                    WHEN 'debt_denied' THEN public.fn_has_permission(st.id_business, st.id, 'take_payment')
                      OR public.fn_has_permission(st.id_business, st.id, 'manage_customers') OR public.fn_has_permission(st.id_business, st.id, 'corrections')
                    ELSE public.fn_has_permission(st.id_business, st.id, 'online_orders') END)))
        END, '[]'::jsonb)) ORDER BY t.created_at), '[]'::jsonb)
    INTO v
    FROM taken t JOIN public.business b ON b.id = t.id_business;
  RETURN v;
END
$$;
ALTER FUNCTION public.push_batch(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_batch(integer) FROM PUBLIC;

-- rpc/register_business.sql
DROP FUNCTION public.register_business(text, text, text, text, text, integer);
CREATE FUNCTION public.register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_email text; v_ok timestamptz; v_origin text; v_type bigint; v_id bigint;
BEGIN
  IF v_uid IS NULL OR auth.jwt() ? 'id_staff' THEN PERFORM public.fn_raise('NO_PERMISSION', 'log in first', NULL, NULL); END IF;
  SELECT pg_catalog.lower(u.email), u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = v_uid;   -- lowercase, as the table requires
  IF v_email IS NULL OR v_ok IS NULL THEN PERFORM public.fn_raise('EMAIL_NOT_VERIFIED', 'confirm your email first', NULL, NULL); END IF;
  v_origin := COALESCE(NULLIF(pg_catalog.current_setting('request.headers', true), ''), '{}')::jsonb ->> 'origin';
  SELECT id INTO v_type FROM public.business_type
   WHERE name = COALESCE(pg_catalog.substring(COALESCE(v_origin, ''), '^https://([a-z]+)\.fasolya\.com$'),
                         -- the developer's own computer (0122): <type>.localhost, which browsers send only from that machine
                         pg_catalog.substring(COALESCE(v_origin, ''), '^http://([a-z]+)\.localhost(:[0-9]{1,5})?$'));
  IF v_type IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'sign up on your business type''s address', NULL, NULL); END IF;
  IF COALESCE(p_organization_slug, '') !~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'
     OR p_organization_slug IN ('login', 'logout', 'signup', 'account', 'orders', 'settings', 'help', 'offline') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a link name of 3 to 40 lowercase letters, digits and hyphens', NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE organization_slug = p_organization_slug) THEN
    PERFORM public.fn_raise('SLUG_TAKEN', 'this link name is taken', 'business', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  IF pg_catalog.btrim(COALESCE(p_name, '')) = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)
     OR COALESCE(p_base_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_base_symbol, '')) = '' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name, time zone and base currency', NULL, NULL);
  END IF;
  INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone, sync_type)
  VALUES (p_organization_slug, v_email, pg_catalog.btrim(p_name), v_type, p_timezone, 'cloud') RETURNING id INTO v_id;
  INSERT INTO public.currency (id_business, code, symbol, is_base)
  VALUES (v_id, p_base_code, p_base_symbol, true);
  -- SUBSCRIPTION RULE: the free first month; its dates are set by the table (trg_business_subscription_period)
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  SELECT v_id, sp.id, 0, sp.currency_code, NULL, pg_catalog.now(), pg_catalog.now() FROM public.subscription_plan sp WHERE sp.is_default;
  RETURN pg_catalog.jsonb_build_object('id_business', v_id);
END
$$;
ALTER FUNCTION public.register_business(text, text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_business(text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_business(text, text, text, text, text) TO authenticated;

-- triggers/fn_reservation_transaction_debt_join.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_debt_join()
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
ALTER FUNCTION public.fn_reservation_transaction_debt_join() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join() FROM PUBLIC;
