-- 0244_money_is_a_number
--
-- RUNS ON: both
-- WHAT:    MONEY IS A NUMBER RULE (owner, 2026-12-06): money is saved as the number people type, numeric(19,3), never in
--          a currency's smallest unit; a currency has no decimal places any more. Rounding to 3 digits happens only when
--          one currency is converted into another (fn_to_base, fn_from_base), and the caps that keep a payment from going
--          past what is left step by 0.01 of the paying currency (CENT STEP RULE). An amount typed with more than 3 digits
--          after the point is refused (AMOUNT_DECIMALS), never rounded by the column without a word.
--          This part, on both: every money column of the tables on both servers, the saved amounts, the removal of
--          currency.decimal_places, and every function and trigger function that scaled by it or held money as bigint.
-- WHY:     The owner had to know and type each currency's decimal places, and the apps had to scale every amount by them;
--          a wrong number made every amount the wrong size, and the scaling kept coming back as bugs (a receipt printed
--          4550 for $45.50). Example: the owner types "1.5 USD = 1,950 IQD"; the app saves 1.5 and 1,950 as they are.
-- SAFE:    Owner's exceptions, 2026-12-06, before launch: a column changes type, currency.decimal_places is removed and
--          function inputs change (Database rules 1; Going back). No real business exists yet; the development database's
--          saved amounts are divided by their currency's unit, once, here (every table on both).
-- MATCHES: sql/tables/add_take_money.sql, sql/tables/business_customer.sql, sql/tables/business_summary.sql,
--          sql/tables/business_supplier_summary.sql, sql/tables/expenditure.sql, sql/tables/invoice.sql,
--          sql/tables/invoice_discount.sql, sql/tables/invoice_transaction.sql,
--          sql/tables/monthly_business_summary_snapshot.sql, sql/tables/product_finish.sql, sql/tables/product_prep.sql,
--          sql/tables/product_price.sql, sql/tables/product_price_history.sql, sql/tables/reservation.sql,
--          sql/tables/reservation_discount.sql, sql/tables/reservation_order.sql, sql/tables/reservation_transaction.sql,
--          sql/tables/currency.sql, sql/rpc/add_currency.sql, sql/rpc/approve_online_order.sql,
--          sql/rpc/cancel_add_take_money.sql, sql/rpc/cancel_expenditure.sql, sql/rpc/cancel_online_order.sql,
--          sql/rpc/close_bill.sql, sql/rpc/correct_batch.sql, sql/rpc/correct_transaction.sql,
--          sql/rpc/discount_applied.sql, sql/rpc/fn_bill_open_debt.sql, sql/rpc/fn_bill_prints.sql,
--          sql/rpc/fn_check_amount.sql, sql/rpc/fn_from_base.sql, sql/rpc/fn_money_back.sql,
--          sql/rpc/fn_place_order_line.sql, sql/rpc/fn_reconcile_fix.sql, sql/rpc/fn_reconcile_truth.sql,
--          sql/rpc/fn_take_payment.sql, sql/rpc/fn_to_base.sql, sql/rpc/list_currencies.sql, sql/rpc/list_stock.sql,
--          sql/rpc/receive_stock.sql, sql/rpc/record_add_take_money.sql, sql/rpc/record_debt_payment.sql,
--          sql/rpc/record_expenditure.sql, sql/rpc/record_invoice_payment.sql, sql/rpc/record_payment.sql,
--          sql/rpc/refund_bill.sql, sql/rpc/return_items.sql, sql/rpc/set_discount.sql, sql/rpc/set_product_prep_cost.sql,
--          sql/rpc/set_product_price.sql, sql/rpc/update_business_customer.sql, sql/rpc/update_currency.sql,
--          sql/rpc/write_off_debt.sql, sql/triggers/fn_add_take_money_fill_base.sql,
--          sql/triggers/fn_business_summary_recompute.sql, sql/triggers/fn_currency_lock_fields.sql,
--          sql/triggers/fn_expenditure_fill_base.sql, sql/triggers/fn_invoice_apply_stock.sql,
--          sql/triggers/fn_invoice_recompute_amount_paid.sql, sql/triggers/fn_invoice_recompute_final_total.sql,
--          sql/triggers/fn_invoice_transaction_fill_base.sql, sql/triggers/fn_invoice_transaction_overpay.sql,
--          sql/triggers/fn_product_finish_set_cost_base.sql, sql/triggers/fn_reservation_apply_line.sql,
--          sql/triggers/fn_reservation_recompute_discount.sql, sql/triggers/fn_reservation_set_is_paid.sql,
--          sql/triggers/fn_reservation_transaction_change_cash.sql, sql/triggers/fn_reservation_transaction_fill_base.sql,
--          sql/triggers/fn_reservation_transaction_overpay_debt.sql, sql/triggers/fn_supplier_summary_recompute.sql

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
 WHERE (c.relname, a.attname) IN (('add_take_money', 'amount'), ('add_take_money', 'amount_in_base_currency'), ('business_customer', 'debt'), ('business_summary', 'balance'), ('business_summary', 'tips'), ('business_summary', 'debt'), ('business_summary', 'customer_debt'), ('business_supplier_summary', 'total_due'), ('business_supplier_summary', 'total_due_base'), ('expenditure', 'amount'), ('expenditure', 'amount_in_base_currency'), ('invoice', 'total'), ('invoice', 'total_base'), ('invoice', 'final_total'), ('invoice', 'final_total_base'), ('invoice', 'amount_paid'), ('invoice', 'amount_paid_base'), ('invoice_discount', 'value'), ('invoice_transaction', 'amount'), ('invoice_transaction', 'amount_in_base_currency'), ('invoice_transaction', 'amount_in_invoice_currency'), ('monthly_business_summary_snapshot', 'balance'), ('monthly_business_summary_snapshot', 'debt'), ('monthly_business_summary_snapshot', 'customer_debt'), ('monthly_business_summary_snapshot', 'tips'), ('product_finish', 'cost'), ('product_finish', 'cost_base'), ('product_finish', 'total_cost'), ('product_prep', 'cost'), ('product_price', 'price'), ('product_price_history', 'price'), ('reservation', 'total'), ('reservation', 'final_total'), ('reservation', 'profit'), ('reservation', 'final_profit'), ('reservation', 'paid'), ('reservation_discount', 'value'), ('reservation_order', 'price_buy'), ('reservation_order', 'price_sell'), ('reservation_transaction', 'amount'), ('reservation_transaction', 'amount_in_base_currency'));
DO $$
DECLARE t record;
BEGIN
  FOR t IN SELECT * FROM money_trigger LOOP
    EXECUTE pg_catalog.format('DROP TRIGGER %I ON %s', t.tgname, t.tbl);
  END LOOP;
END $$;
ALTER TABLE public.add_take_money ALTER COLUMN amount TYPE numeric(19,3), ALTER COLUMN amount_in_base_currency TYPE numeric(19,3);
ALTER TABLE public.business_customer ALTER COLUMN debt TYPE numeric(19,3);
ALTER TABLE public.business_summary ALTER COLUMN balance TYPE numeric(19,3), ALTER COLUMN tips TYPE numeric(19,3), ALTER COLUMN debt TYPE numeric(19,3), ALTER COLUMN customer_debt TYPE numeric(19,3);
ALTER TABLE public.business_supplier_summary ALTER COLUMN total_due TYPE numeric(19,3), ALTER COLUMN total_due_base TYPE numeric(19,3);
ALTER TABLE public.expenditure ALTER COLUMN amount TYPE numeric(19,3), ALTER COLUMN amount_in_base_currency TYPE numeric(19,3);
ALTER TABLE public.invoice ALTER COLUMN total TYPE numeric(19,3), ALTER COLUMN total_base TYPE numeric(19,3), ALTER COLUMN final_total TYPE numeric(19,3), ALTER COLUMN final_total_base TYPE numeric(19,3), ALTER COLUMN amount_paid TYPE numeric(19,3), ALTER COLUMN amount_paid_base TYPE numeric(19,3);
ALTER TABLE public.invoice_discount ALTER COLUMN value TYPE numeric(19,3);
ALTER TABLE public.invoice_transaction ALTER COLUMN amount TYPE numeric(19,3), ALTER COLUMN amount_in_base_currency TYPE numeric(19,3), ALTER COLUMN amount_in_invoice_currency TYPE numeric(19,3);
ALTER TABLE public.monthly_business_summary_snapshot ALTER COLUMN balance TYPE numeric(19,3), ALTER COLUMN debt TYPE numeric(19,3), ALTER COLUMN customer_debt TYPE numeric(19,3), ALTER COLUMN tips TYPE numeric(19,3);
ALTER TABLE public.product_finish ALTER COLUMN cost TYPE numeric(19,3), ALTER COLUMN cost_base TYPE numeric(19,3), ALTER COLUMN total_cost TYPE numeric(19,3);
ALTER TABLE public.product_prep ALTER COLUMN cost TYPE numeric(19,3);
ALTER TABLE public.product_price ALTER COLUMN price TYPE numeric(19,3);
ALTER TABLE public.product_price_history ALTER COLUMN price TYPE numeric(19,3);
ALTER TABLE public.reservation ALTER COLUMN total TYPE numeric(19,3), ALTER COLUMN final_total TYPE numeric(19,3), ALTER COLUMN profit TYPE numeric(19,3), ALTER COLUMN final_profit TYPE numeric(19,3), ALTER COLUMN paid TYPE numeric(19,3);
ALTER TABLE public.reservation_discount ALTER COLUMN value TYPE numeric(19,3);
ALTER TABLE public.reservation_order ALTER COLUMN price_buy TYPE numeric(19,3), ALTER COLUMN price_sell TYPE numeric(19,3);
ALTER TABLE public.reservation_transaction ALTER COLUMN amount TYPE numeric(19,3), ALTER COLUMN amount_in_base_currency TYPE numeric(19,3);

-- every saved amount becomes its plain number, with the table's own triggers off: nothing else changes (no Log row,
-- no sync row: each server converts its own copy in this same migration)
ALTER TABLE public.add_take_money DISABLE TRIGGER USER;
UPDATE public.add_take_money SET amount = amount / pg_temp.unit(id_business, id_currency), amount_in_base_currency = amount_in_base_currency / pg_temp.base_unit(id_business);
ALTER TABLE public.add_take_money ENABLE TRIGGER USER;
ALTER TABLE public.business_customer DISABLE TRIGGER USER;
UPDATE public.business_customer SET debt = debt / pg_temp.base_unit(id_business);
ALTER TABLE public.business_customer ENABLE TRIGGER USER;
ALTER TABLE public.business_summary DISABLE TRIGGER USER;
UPDATE public.business_summary SET balance = balance / pg_temp.unit(id_business, id_currency), tips = tips / pg_temp.unit(id_business, id_currency), debt = debt / pg_temp.unit(id_business, id_currency), customer_debt = customer_debt / pg_temp.unit(id_business, id_currency);
ALTER TABLE public.business_summary ENABLE TRIGGER USER;
ALTER TABLE public.business_supplier_summary DISABLE TRIGGER USER;
UPDATE public.business_supplier_summary SET total_due = total_due / pg_temp.unit(id_business, id_currency), total_due_base = total_due_base / pg_temp.base_unit(id_business);
ALTER TABLE public.business_supplier_summary ENABLE TRIGGER USER;
ALTER TABLE public.expenditure DISABLE TRIGGER USER;
UPDATE public.expenditure SET amount = amount / pg_temp.unit(id_business, id_currency), amount_in_base_currency = amount_in_base_currency / pg_temp.base_unit(id_business);
ALTER TABLE public.expenditure ENABLE TRIGGER USER;
ALTER TABLE public.invoice DISABLE TRIGGER USER;
UPDATE public.invoice SET total = total / pg_temp.unit(id_business, id_currency), final_total = final_total / pg_temp.unit(id_business, id_currency), amount_paid = amount_paid / pg_temp.unit(id_business, id_currency), total_base = total_base / pg_temp.base_unit(id_business), final_total_base = final_total_base / pg_temp.base_unit(id_business), amount_paid_base = amount_paid_base / pg_temp.base_unit(id_business);
ALTER TABLE public.invoice ENABLE TRIGGER USER;
ALTER TABLE public.invoice_discount DISABLE TRIGGER USER;
UPDATE public.invoice_discount SET value = value / (SELECT pg_temp.unit(i.id_business, i.id_currency) FROM public.invoice i WHERE i.id_business = invoice_discount.id_business AND i.id = invoice_discount.id_invoice) WHERE type = 'amount';
ALTER TABLE public.invoice_discount ENABLE TRIGGER USER;
ALTER TABLE public.invoice_transaction DISABLE TRIGGER USER;
UPDATE public.invoice_transaction SET amount = amount / pg_temp.unit(id_business, id_currency), amount_in_base_currency = amount_in_base_currency / pg_temp.base_unit(id_business), amount_in_invoice_currency = amount_in_invoice_currency / (SELECT pg_temp.unit(i.id_business, i.id_currency) FROM public.invoice i WHERE i.id_business = invoice_transaction.id_business AND i.id = invoice_transaction.id_invoice);
ALTER TABLE public.invoice_transaction ENABLE TRIGGER USER;
ALTER TABLE public.monthly_business_summary_snapshot DISABLE TRIGGER USER;
UPDATE public.monthly_business_summary_snapshot SET balance = balance / pg_temp.unit(id_business, id_currency), debt = debt / pg_temp.unit(id_business, id_currency), customer_debt = customer_debt / pg_temp.unit(id_business, id_currency), tips = tips / pg_temp.unit(id_business, id_currency);
ALTER TABLE public.monthly_business_summary_snapshot ENABLE TRIGGER USER;
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.product_finish SET total_cost = total_cost / COALESCE((SELECT pg_temp.unit(i.id_business, i.id_currency) FROM public.invoice i WHERE i.id_business = product_finish.id_business AND i.id = product_finish.id_invoice), pg_temp.base_unit(id_business)), cost = cost / COALESCE((SELECT pg_temp.unit(i.id_business, i.id_currency) FROM public.invoice i WHERE i.id_business = product_finish.id_business AND i.id = product_finish.id_invoice), pg_temp.base_unit(id_business)), cost_base = cost_base / pg_temp.base_unit(id_business);
ALTER TABLE public.product_finish ENABLE TRIGGER USER;
ALTER TABLE public.product_prep DISABLE TRIGGER USER;
UPDATE public.product_prep SET cost = cost / pg_temp.base_unit(id_business);
ALTER TABLE public.product_prep ENABLE TRIGGER USER;
ALTER TABLE public.product_price DISABLE TRIGGER USER;
UPDATE public.product_price SET price = price / pg_temp.base_unit(id_business);
ALTER TABLE public.product_price ENABLE TRIGGER USER;
ALTER TABLE public.product_price_history DISABLE TRIGGER USER;
UPDATE public.product_price_history SET price = price / pg_temp.base_unit(id_business);
ALTER TABLE public.product_price_history ENABLE TRIGGER USER;
ALTER TABLE public.reservation DISABLE TRIGGER USER;
UPDATE public.reservation SET total = total / pg_temp.base_unit(id_business), final_total = final_total / pg_temp.base_unit(id_business), profit = profit / pg_temp.base_unit(id_business), final_profit = final_profit / pg_temp.base_unit(id_business), paid = paid / pg_temp.base_unit(id_business);
ALTER TABLE public.reservation ENABLE TRIGGER USER;
ALTER TABLE public.reservation_discount DISABLE TRIGGER USER;
UPDATE public.reservation_discount SET value = value / pg_temp.base_unit(id_business) WHERE type = 'amount';
ALTER TABLE public.reservation_discount ENABLE TRIGGER USER;
ALTER TABLE public.reservation_order DISABLE TRIGGER USER;
UPDATE public.reservation_order SET price_buy = price_buy / pg_temp.base_unit(id_business), price_sell = price_sell / pg_temp.base_unit(id_business);
ALTER TABLE public.reservation_order ENABLE TRIGGER USER;
ALTER TABLE public.reservation_transaction DISABLE TRIGGER USER;
UPDATE public.reservation_transaction SET amount = amount / pg_temp.unit(id_business, id_currency), amount_in_base_currency = amount_in_base_currency / pg_temp.base_unit(id_business);
ALTER TABLE public.reservation_transaction ENABLE TRIGGER USER;

DO $$
DECLARE t record;
BEGIN
  FOR t IN SELECT * FROM money_trigger LOOP
    EXECUTE t.def;
    IF t.tgenabled = 'A' THEN EXECUTE pg_catalog.format('ALTER TABLE %s ENABLE ALWAYS TRIGGER %I', t.tbl, t.tgname); END IF;
  END LOOP;
END $$;

-- tables/currency.sql: no decimal places (its trigger reads the column in its WHEN, so it is made again below)
DROP TRIGGER trg_currency_lock_fields ON public.currency;
ALTER TABLE public.currency DROP COLUMN decimal_places;

-- rpc/add_currency.sql
DROP FUNCTION public.add_currency(text, text, integer);
CREATE FUNCTION public.add_currency(p_code text, p_symbol text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF COALESCE(p_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_symbol, '')) = ''
     OR EXISTS (SELECT 1 FROM public.currency WHERE id_business = l.o_id_business AND code = p_code) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new 3-letter code and a symbol', 'currency', NULL);
  END IF;
  INSERT INTO public.currency (id_business, code, symbol) VALUES (l.o_id_business, p_code, p_symbol)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'insert', pg_catalog.jsonb_build_object('code', p_code), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_currency(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_currency(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_currency(text, text) TO authenticated;

-- rpc/approve_online_order.sql
CREATE OR REPLACE FUNCTION public.approve_online_order(p_id_business bigint, p_id_staff bigint, p_lines jsonb, p_order_type public.order_type,
  p_id_customer uuid, p_id_reservation bigint, p_delivery_phone text, p_delivery_address text,
  p_id_reservation_gift_receiver bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_bill bigint; v_track bigint; ln jsonb; v_ids jsonb := '[]'::jsonb; v_line bigint;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  PERFORM 1 FROM public.staff WHERE id_business = p_id_business AND id = p_id_staff AND is_active AND NOT is_deleted FOR SHARE;
  IF NOT FOUND OR NOT public.fn_has_permission(p_id_business, p_id_staff, 'online_orders') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission online_orders needed', 'staff', p_id_staff);
  END IF;
  IF p_lines IS NULL OR pg_catalog.jsonb_array_length(p_lines) = 0
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE (x ->> 'price_shown') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'no lines to approve, or a line without the price the customer was shown', NULL, NULL);
  END IF;
  SELECT ro.id_reservation INTO v_bill FROM public.reservation_order ro
   WHERE ro.id_business = p_id_business AND NOT ro.is_deleted
     AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x)
   LIMIT 1;
  IF v_bill IS NULL THEN
    v_bill := p_id_reservation;
    -- 0226: a delivery or takeaway joins the given bill (its order's accepted lines) only while that order is still being
    -- cooked: once 'done' or 'shipping' the food is at the counter or on the road, and its step can never go back to
    -- 'preparing', so the line would be billed on an order that already left. Then it gets a bill of its own, below.
    -- Example: Sara's burger left with the driver, her bill open until he brings the cash; her fries, accepted late, were
    -- printed onto that bill, she paid for them and they stayed in the kitchen.
    IF v_bill IS NOT NULL AND p_order_type IN ('delivery', 'takeaway') THEN
      SELECT r.id INTO v_bill FROM public.reservation r
        JOIN public.customer_order_tracking t ON t.id_business = r.id_business AND t.id_reservation = r.id
       WHERE r.id_business = p_id_business AND r.id = p_id_reservation AND NOT r.is_discharged AND t.status = 'preparing'
         FOR UPDATE OF r, t;
    END IF;
    IF v_bill IS NULL THEN
      -- ORDER SENT AGAIN RULE (0218): its lines were taken off, but its own bill still waits for them
      SELECT r.id INTO v_bill FROM public.reservation r
        JOIN public.customer_order_tracking t ON t.id_business = r.id_business AND t.id_reservation = r.id
       WHERE r.id_business = p_id_business AND NOT r.is_discharged AND t.status = 'preparing'
         AND EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = r.id_business AND ro.id_reservation = r.id
                        AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x))
       ORDER BY r.id DESC LIMIT 1 FOR UPDATE OF r, t;
    END IF;
    IF v_bill IS NULL THEN
      INSERT INTO public.reservation (id_business, order_type) VALUES (p_id_business, p_order_type) RETURNING id INTO v_bill;
      IF p_order_type IN ('delivery', 'takeaway') THEN
        INSERT INTO public.customer_order_tracking (id_business, id_reservation, order_type, id_customer, delivery_phone, delivery_address)
        VALUES (p_id_business, v_bill, p_order_type, p_id_customer, p_delivery_phone, p_delivery_address) RETURNING id INTO v_track;
        INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (p_id_business, v_track, 'preparing');
      END IF;
    END IF;
  END IF;
  FOR ln IN SELECT x FROM pg_catalog.jsonb_array_elements(p_lines) x ORDER BY (x ->> 'id_pending')::bigint LOOP
    v_line := public.fn_place_order_line(p_id_business, p_id_staff, v_bill, (ln ->> 'id_product')::bigint, (ln ->> 'quantity')::numeric,
      ln ->> 'note', NULL, (ln ->> 'id_pending')::bigint, p_id_customer, p_id_reservation_gift_receiver);
    -- SHOWN PRICE RULE: the line was billed at today's price (LINE PRICE RULE, read under its lock); it must be the one shown
    IF (SELECT price_sell FROM public.reservation_order WHERE id_business = p_id_business AND id = v_line) <> (ln ->> 'price_shown')::numeric THEN
      PERFORM public.fn_raise('PRICE_CHANGED', pg_catalog.format('the price of product %s changed after the customer ordered: reject the order so they can order again',
        ln ->> 'id_product'), 'product', (ln ->> 'id_product')::bigint);
    END IF;
    v_ids := v_ids || pg_catalog.to_jsonb((ln ->> 'id_pending')::bigint);
  END LOOP;
  PERFORM public.fn_log(p_id_business, 'reservation', v_bill, 'update', pg_catalog.jsonb_build_object('approved_online_order', v_ids), p_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_reservation', v_bill, 'approved', v_ids);
END
$$;
ALTER FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) FROM PUBLIC;

-- rpc/cancel_add_take_money.sql
CREATE OR REPLACE FUNCTION public.cancel_add_take_money(p_id bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_cash_drawer');

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.add_take_money o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'add_take_money', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'add_take_money', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'add_take_money', p_id);
  END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency,
    id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_currency')::bigint, 1, (v_old ->> 'id_staff')::bigint, -(v_old ->> 'amount')::numeric, 0, p_id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_add_take_money(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_add_take_money(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_add_take_money(bigint, text) TO authenticated;

-- rpc/cancel_expenditure.sql
CREATE OR REPLACE FUNCTION public.cancel_expenditure(p_id bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_expense');

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.expenditure o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'expenditure', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'expenditure', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'expenditure', p_id);
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, recipient_name, id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_expenditure_type')::bigint, (v_old ->> 'id_currency')::bigint, 1, -(v_old ->> 'amount')::numeric, 0,
    (v_old ->> 'payment_method')::public.payment_method, (v_old ->> 'id_staff')::bigint, 'x', p_id, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_expenditure(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_expenditure(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_expenditure(bigint, text) TO authenticated;

-- rpc/cancel_online_order.sql
CREATE OR REPLACE FUNCTION public.cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_bill bigint; v_paid numeric; v_status public.order_step;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');

  IF pg_catalog.btrim(COALESCE(p_reason, '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'say why, the customer sees it', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT id_reservation INTO v_bill FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT paid INTO v_paid FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking FOR UPDATE;
  IF v_status NOT IN ('preparing', 'done') THEN
    PERFORM public.fn_raise('STATUS_ALREADY_CHANGED', 'the order is on its way or handed over', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  IF v_paid > 0 THEN PERFORM public.fn_raise('REFUND_FIRST', 'refund what the customer paid first', 'reservation', v_bill); END IF;
  UPDATE public.reservation_order SET is_deleted = true, is_wasted = COALESCE(p_is_wasted, false), deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id_reservation = v_bill AND parent_order_id IS NULL AND NOT is_deleted;
  INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason)
  VALUES (l.o_id_business, p_id_customer_order_tracking, 'cancelled', p_reason) RETURNING id INTO v_id;
  PERFORM public.discharge_reservation(l.o_id_business, v_bill);
  PERFORM public.fn_log(l.o_id_business, 'customer_order_tracking', v_id, 'update', pg_catalog.jsonb_build_object('status', 'cancelled', 'reason', p_reason, 'id_reservation', v_bill), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_online_order(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_online_order(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_online_order(bigint, text, boolean) TO authenticated;

-- rpc/close_bill.sql
DROP FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text, bigint, bigint, bigint, text);
CREATE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
  p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
  p_name text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left numeric; v_base bigint; v_settled jsonb := '{}'::jsonb;
  c public.business_customer%ROWTYPE; t public.customer_order_tracking%ROWTYPE; v_debt numeric := 0; v_wo numeric := 0;
  v_req jsonb; v_name text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method,
    'da', p_debt_amount, 'wa', p_write_off_amount, 'dr', p_id_debt_request, 'n', p_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF r.is_discharged THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is already closed', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_left := r.final_total - r.paid;

  -- REQUEST VALIDATION RULE: the split amounts belong to 'split' only, each 0 or more, and together exactly what is left
  -- (0229). Why exactly: anything else would close a bill that is not settled, or settle more than it owes.
  IF (p_debt_amount IS NOT NULL OR p_write_off_amount IS NOT NULL) AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a debt or write-off amount goes only with the settle way split', 'reservation', p_id_reservation);
  END IF;
  IF p_settle_way = 'split' THEN
    v_debt := COALESCE(p_debt_amount, 0); v_wo := COALESCE(p_write_off_amount, 0);
    IF v_debt < 0 OR v_wo < 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'the debt and the write-off are 0 or more', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(v_debt, 'reservation', p_id_reservation);   -- NUMBER LIMIT RULE (0144), before adding them
    PERFORM public.fn_check_amount(v_wo, 'reservation', p_id_reservation);
    IF v_debt + v_wo <> GREATEST(v_left, 0) THEN
      PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: %s left, the debt and write-off make %s', p_id_reservation,
        GREATEST(v_left, 0), v_debt + v_wo), 'reservation', p_id_reservation);
    END IF;
  ELSIF v_left > 0 AND p_settle_way = 'debt' THEN
    v_debt := v_left;
  ELSIF v_left > 0 AND p_settle_way = 'write_off' THEN
    v_wo := v_left;
  END IF;

  IF v_left > 0 AND p_settle_way = 'payment' THEN
    v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
      p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
  ELSIF v_left > 0 AND p_settle_way IS DISTINCT FROM 'debt' AND p_settle_way IS DISTINCT FROM 'write_off'
        AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt, write_off or split', 'reservation', p_id_reservation);
  END IF;
  -- DEBT CONFIRMED FIRST RULE (0235): a debt on a customer with the app comes from the request they confirmed, and only
  -- from it; a name is typed only for that customer's new row
  IF p_id_debt_request IS NOT NULL AND (v_debt = 0 OR p_id_business_customer IS NOT NULL)
     OR p_name IS NOT NULL AND p_id_debt_request IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt request goes alone with a debt, a name only with it', 'reservation', p_id_reservation);
  END IF;
  IF v_debt > 0 AND p_id_debt_request IS NOT NULL THEN
    v_req := public.fn_debt_request_read(l.o_id_business, p_id_reservation, p_id_debt_request);
    IF v_req IS NULL OR v_req ->> 'status' NOT IN ('pending', 'confirmed', 'denied') THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('no open debt request %s on bill %s', p_id_debt_request, p_id_reservation), 'debt_request', p_id_debt_request);
    ELSIF v_req ->> 'status' = 'pending' THEN
      PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt yet', 'debt_request', p_id_debt_request);
    ELSIF v_req ->> 'status' = 'denied' THEN
      PERFORM public.fn_raise('DEBT_DENIED', 'the customer said they do not owe this debt', 'debt_request', p_id_debt_request);
    END IF;
    IF (v_req ->> 'amount')::numeric <> v_debt THEN
      PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', pg_catalog.format('the customer confirmed %s, the debt is %s', v_req ->> 'amount', v_debt), 'debt_request', p_id_debt_request);
    END IF;
    SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id_customer = (v_req ->> 'id_customer')::uuid
       AND NOT is_deleted FOR UPDATE;
    IF NOT FOUND THEN
      v_name := COALESCE(NULLIF(pg_catalog.btrim(p_name), ''), v_req ->> 'name');
      IF pg_catalog.char_length(v_name) > 200 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', 'reservation', p_id_reservation);
      END IF;
      IF EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND NOT is_deleted
                   AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(v_name))) THEN
        PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: type the full name', 'debt_request', p_id_debt_request);
      END IF;
      INSERT INTO public.business_customer (id_business, name, id_customer) VALUES (l.o_id_business, v_name, (v_req ->> 'id_customer')::uuid)
      RETURNING * INTO c;
      PERFORM public.fn_log(l.o_id_business, 'business_customer', c.id, 'insert', pg_catalog.jsonb_build_object('from_debt_request', p_id_debt_request), l.o_id_staff, NULL);
    END IF;
    -- the phone they shared for this debt is the number staff call; kept on another customer already, that one has it
    IF c.phone_number IS DISTINCT FROM v_req ->> 'phone' AND NOT EXISTS (SELECT 1 FROM public.business_customer
         WHERE id_business = l.o_id_business AND NOT is_deleted AND phone_number = v_req ->> 'phone') THEN
      PERFORM public.fn_log(l.o_id_business, 'business_customer', c.id, 'update', pg_catalog.jsonb_build_object('phone_number',
        pg_catalog.jsonb_build_object('old_value', c.phone_number, 'new_value', v_req ->> 'phone')), l.o_id_staff, NULL);
      UPDATE public.business_customer SET phone_number = v_req ->> 'phone' WHERE id_business = l.o_id_business AND id = c.id RETURNING * INTO c;
    END IF;
  ELSIF v_debt > 0 THEN
    SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
    END IF;
    IF c.id_customer IS NOT NULL THEN
      PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: ask them at the table to confirm the debt', 'business_customer', c.id);
    END IF;
  END IF;
  IF v_debt > 0 THEN
    IF NOT c.is_active OR c.is_deleted THEN
      PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', c.id), 'business_customer', c.id);
    END IF;
  END IF;
  IF v_wo > 0 THEN
    IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
    END IF;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
    END IF;
  END IF;
  IF v_debt > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_business_customer, id_staff, note, id_debt_request)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt', v_debt, 0, c.id, l.o_id_staff, p_note, p_id_debt_request);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'id_business_customer', c.id);
  END IF;
  IF v_wo > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'write_off', v_wo, 0, l.o_id_staff, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('write_off', v_wo);
  END IF;
  IF v_left < 0 THEN
    -- CASH BACK RULE: cash given back at closing is at most the cash that came in on this bill (in the base currency;
    -- change rows and cancellations count, they are cash rows too). Card or transfer money never leaves the drawer.
    IF COALESCE(p_refund_method, 'cash') = 'cash' AND -v_left > COALESCE((SELECT SUM(amount_in_base_currency)
         FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
          AND type IN ('payment', 'refund') AND payment_method = 'cash'), 0) THEN
      PERFORM public.fn_raise('CASH_BACK_TOO_BIG', pg_catalog.format('bill %s: %s would go back in cash, more than the cash paid on it',
        p_id_reservation, -v_left), 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'refund', COALESCE(p_refund_method, 'cash'), v_left, 0, l.o_id_staff, 'paid above the total');
    v_settled := pg_catalog.jsonb_build_object('refund', -v_left);
  END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.paid <> r.final_total THEN
    PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: total %s, settled %s', r.id, r.final_total, r.paid), 'reservation', r.id);
  END IF;

  SELECT * INTO t FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation FOR UPDATE;
  IF FOUND THEN
    IF t.status = 'preparing' THEN
      PERFORM public.fn_raise('ORDER_NOT_READY', 'the order is still being prepared', 'customer_order_tracking', t.id);
    ELSIF t.status = 'done' AND t.order_type = 'takeaway' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'picked_up');
    ELSIF t.status = 'done' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'shipping');
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    ELSIF t.status = 'shipping' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    END IF;
  END IF;

  PERFORM public.discharge_reservation(l.o_id_business, p_id_reservation);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'is_discharged', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true), 'settled', v_settled), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'settled', v_settled));
END
$$;
ALTER FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text) TO authenticated;

-- rpc/correct_batch.sql
DROP FUNCTION public.correct_batch(bigint, numeric, bigint, text);
CREATE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_prod bigint; v_moved numeric; v_paid numeric; v_final numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF FOUND THEN
    PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  END IF;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish
               AND NOT (id_reservation = ANY (COALESCE(v_bills, '{}')))) THEN
    PERFORM public.fn_raise('BATCH_BUSY', 'a sale used this batch at the same moment; try again', 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product_finish', p_id_product_finish);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product_finish', p_id_product_finish);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product_finish', p_id_product_finish);
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  -- its triggers derive cost and cost_base from the total (BATCH TOTAL RULE) and redo item_left and the invoice
  UPDATE public.product_finish SET quantity = p_quantity, total_cost = p_total_cost WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF b.id_invoice IS NOT NULL THEN
    SELECT amount_paid, final_total INTO v_paid, v_final FROM public.invoice WHERE id_business = l.o_id_business AND id = b.id_invoice;
    IF v_paid > v_final THEN
      PERFORM public.fn_raise('OVERPAY', 'the invoice would be paid more than its new total; record the supplier''s refund first',
        'invoice', b.id_invoice);
    END IF;
  END IF;
  UPDATE public.reservation_order ro SET price_buy = pf.cost_base, updated_at = pg_catalog.now()
    FROM public.product_finish pf
   WHERE ro.id_business = l.o_id_business AND ro.id_product_finish = p_id_product_finish
     AND pf.id_business = ro.id_business AND pf.id = ro.id_product_finish AND ro.price_buy <> pf.cost_base;
  PERFORM pg_catalog.set_config('app.correct_batch', 'off', true);
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'update', pg_catalog.jsonb_build_object(
    'quantity', pg_catalog.jsonb_build_object('old_value', b.quantity, 'new_value', p_quantity),
    'total_cost', pg_catalog.jsonb_build_object('old_value', b.total_cost, 'new_value', p_total_cost), 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;
ALTER FUNCTION public.correct_batch(bigint, numeric, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, numeric, text) TO authenticated;

-- rpc/correct_transaction.sql
DROP FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, bigint, text, text);
CREATE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; o public.reservation_transaction%ROWTYPE; r public.reservation%ROWTYPE; ch record;
  v_method public.payment_method; v_cust bigint; v_cur bigint; v_amt numeric; v_new bigint; v_gap numeric; v_base bigint;
  v_settled jsonb := '{}'::jsonb; v_moves boolean; p_id_reservation bigint;
  v_con text;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
    PERFORM public.fn_check_amount(p_amount, NULL, NULL);
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'reservation_transaction', p_id_transaction); END IF;
    p_id_reservation := o.id_reservation;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.is_change OR o.type IN ('write_off', 'debt_write_off') OR o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'change rows, write-offs and cancellations have nothing to correct', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    v_moves := o.type IN ('payment', 'refund', 'debt_payment', 'tip');
    v_method := CASE WHEN v_moves THEN COALESCE(p_payment_method, o.payment_method) END;
    v_cust := CASE WHEN o.type IN ('debt', 'debt_payment') THEN COALESCE(p_id_business_customer, o.id_business_customer) ELSE o.id_business_customer END;
    v_cur := CASE WHEN v_moves THEN COALESCE(p_id_currency, o.id_currency) ELSE o.id_currency END;
    v_amt := CASE WHEN v_moves AND p_amount IS NOT NULL THEN CASE WHEN o.type = 'refund' THEN -pg_catalog.abs(p_amount) ELSE pg_catalog.abs(p_amount) END ELSE o.amount END;
    IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
       OR (p_amount IS NOT NULL AND p_amount = 0)
       OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
           AND v_cur = o.id_currency AND v_amt = o.amount) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
    END IF;
    IF v_cust IS DISTINCT FROM o.id_business_customer THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
    END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;

    -- cancel the row and its change rows, then save the corrected copy and the change again with it
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
    RETURNING id INTO v_new;
    FOR ch IN SELECT c.* FROM public.reservation_transaction c WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id
                 AND c.is_change AND c.id_reversed_transaction IS NULL
                 AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id) LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note);
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
        id_payment_transaction, amount, amount_in_base_currency, id_staff, id_corrected_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, 'refund', 'cash', true, v_new, ch.amount, 0, ch.id_staff, ch.id, p_note);
    END LOOP;

    SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
    IF r.is_discharged THEN
      v_gap := r.final_total - r.paid;
      SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
      IF v_gap > 0 AND p_settle_way = 'write_off' THEN
        IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
          PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
        END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'write_off', v_gap, 0, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('write_off', v_gap);
      ELSIF v_gap > 0 AND p_settle_way = 'debt' THEN
        PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer AND is_active AND NOT is_deleted FOR UPDATE;
        IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', p_id_business_customer); END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
          id_business_customer, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt', v_gap, 0, p_id_business_customer, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('debt', v_gap);
      ELSIF v_gap < 0 THEN
        IF p_settle_way NOT IN ('cash', 'card', 'transfer') THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
        END IF;
        v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, p_settle_way::public.payment_method, p_note);
      ELSIF v_gap > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'the bill is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
      END IF;
    END IF;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'update', pg_catalog.jsonb_build_object(
      'corrected_by', v_new, 'payment_method', v_method, 'id_business_customer', v_cust, 'id_currency', v_cur, 'amount', v_amt,
      'settled', v_settled, 'note', p_note), l.o_id_staff, NULL);
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
      pg_catalog.jsonb_build_object('cancelled', o.id, 'corrected', v_new, 'settled', v_settled));
EXCEPTION WHEN check_violation THEN
  -- DEBT RULE: the customer's debt table rules refuse it; give the cashier the reason and the next step (CLEAR ERRORS, 0130)
  GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
  IF v_con = 'business_customer_debt_check' THEN
    PERFORM public.fn_raise('DEBT_ALREADY_PAID', 'part of this debt was already paid: cancel that payment first', 'reservation_transaction', p_id_transaction);
  ELSIF v_con = 'business_customer_removed_no_debt_check' THEN
    PERFORM public.fn_raise('CUSTOMER_REMOVED', 'this customer was removed: their debt can no longer change', 'reservation_transaction', p_id_transaction);
  END IF;
  RAISE;
END;
END
$$;
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text) TO authenticated;

-- rpc/discount_applied.sql
DROP FUNCTION public.discount_applied(bigint, public.discount_type, bigint);
CREATE FUNCTION public.discount_applied(p_total numeric, p_type public.discount_type, p_value numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_type IS NULL THEN p_total
    WHEN p_type = 'amount' THEN GREATEST(0, p_total - p_value)
    ELSE p_total - pg_catalog.round(p_total * p_value / 100, 3)
  END
$$;
ALTER FUNCTION public.discount_applied(numeric, public.discount_type, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.discount_applied(numeric, public.discount_type, numeric) FROM PUBLIC;

-- rpc/fn_bill_open_debt.sql
DROP FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint);
CREATE FUNCTION public.fn_bill_open_debt(p_id_business bigint, p_id_reservation bigint, p_id_business_customer bigint)
RETURNS numeric
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency
                           ELSE -amount_in_base_currency END), 0)
    FROM public.reservation_transaction
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation
     AND id_business_customer = p_id_business_customer
     AND type IN ('debt', 'debt_payment', 'debt_write_off')
$$;
ALTER FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint) FROM PUBLIC;

-- rpc/fn_bill_prints.sql
CREATE OR REPLACE FUNCTION public.fn_bill_prints(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH pr AS (
    SELECT hardware_id, name, paper_mm FROM public.printer WHERE id_business = p_id_business AND prints_bills
  ), waiting AS (
    SELECT r.*, CASE WHEN r.receipt_print_at IS NOT NULL THEN 'receipt' ELSE 'bill' END AS kind,
           COALESCE(r.receipt_print_at, r.bill_print_at) AS since
      FROM public.reservation r
     WHERE r.id_business = p_id_business AND (r.bill_print_at IS NOT NULL OR r.receipt_print_at IS NOT NULL)
       AND EXISTS (SELECT 1 FROM pr)
     ORDER BY COALESCE(r.receipt_print_at, r.bill_print_at), r.id
     LIMIT 20
  )
  SELECT pg_catalog.jsonb_build_object(
    'printer', (SELECT pg_catalog.to_jsonb(pr) FROM pr),
    'bills', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_reservation', w.id, 'kind', w.kind, 'since', w.since, 'order_type', w.order_type,
      'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = w.id_business AND pl.id = w.id_place),
      'business', (SELECT b.name FROM public.business b WHERE b.id = w.id_business),
      'opened_at', w.created_at, 'closed_at', w.discharged_at,
      'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol)
                     FROM public.currency c WHERE c.id_business = w.id_business AND c.is_base),
      'total', w.total, 'final_total', w.final_total, 'paid', w.paid,
      -- one line per dish and price; "amount" adds each row's own rounding, so the lines add up to the total exactly
      'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell,
                  'amount', x.amount) ORDER BY x.first)
                FROM (SELECT o.id_product, o.price_sell, pg_catalog.sum(o.quantity) AS q, pg_catalog.sum(pg_catalog.round(o.quantity * o.price_sell, 3)) AS amount,
                             pg_catalog.min(o.id) AS first
                        FROM public.reservation_order o
                       WHERE o.id_business = w.id_business AND o.id_reservation = w.id AND NOT o.is_deleted
                       GROUP BY o.id_product, o.price_sell) x
                JOIN public.product p ON p.id_business = w.id_business AND p.id = x.id_product), '[]'::jsonb),
      -- a cancelled row and the row that cancels it share type, method, currency and customer, so they add up to 0
      'money', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('type', m.type, 'method', m.payment_method, 'change', m.is_change,
                  'amount', m.amount,
                  'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol)
                                 FROM public.currency c WHERE c.id_business = w.id_business AND c.id = m.id_currency),
                  'customer', (SELECT bc.name FROM public.business_customer bc WHERE bc.id_business = w.id_business AND bc.id = m.id_business_customer))
                  ORDER BY m.first)
                FROM (SELECT t.type, t.payment_method, t.is_change, t.id_currency, t.id_business_customer,
                             pg_catalog.sum(t.amount) AS amount, pg_catalog.min(t.id) AS first
                        FROM public.reservation_transaction t
                       WHERE t.id_business = w.id_business AND t.id_reservation = w.id
                       GROUP BY t.type, t.payment_method, t.is_change, t.id_currency, t.id_business_customer
                      HAVING pg_catalog.sum(t.amount) <> 0) m), '[]'::jsonb)
    ) ORDER BY w.since, w.id) FROM waiting w), '[]'::jsonb))
$$;
ALTER FUNCTION public.fn_bill_prints(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_prints(bigint) FROM PUBLIC;

-- rpc/fn_check_amount.sql
CREATE OR REPLACE FUNCTION public.fn_check_amount(p_amount numeric, p_table text, p_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF p_amount IS NOT NULL AND pg_catalog.abs(p_amount) > 1000000000000000 THEN
    PERFORM public.fn_raise('NUMBER_TOO_BIG', 'an amount is at most 1,000,000,000,000,000', p_table, p_id);
  END IF;
  IF p_amount IS NOT NULL AND p_amount <> pg_catalog.round(p_amount, 3) THEN
    PERFORM public.fn_raise('AMOUNT_DECIMALS', 'an amount has at most 3 digits after the point', p_table, p_id);
  END IF;
END
$$;
ALTER FUNCTION public.fn_check_amount(numeric, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_check_amount(numeric, text, bigint) FROM PUBLIC;

-- rpc/fn_from_base.sql
DROP FUNCTION public.fn_from_base(bigint, numeric, integer, integer);
CREATE FUNCTION public.fn_from_base(p_amount_base numeric, p_rate numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount_base / p_rate, 3)
$$;
ALTER FUNCTION public.fn_from_base(numeric, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_from_base(numeric, numeric) FROM PUBLIC;

-- rpc/fn_money_back.sql
DROP FUNCTION public.fn_money_back(bigint, bigint, bigint, bigint, public.payment_method, text);
CREATE FUNCTION public.fn_money_back(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_rest numeric := COALESCE(p_amount, 0); v_base bigint; v_cust bigint; v_take numeric; v_open numeric; v_owes numeric;
  r1 numeric := 0; r2 numeric := 0; r3 numeric := 0;
BEGIN
  IF v_rest <= 0 THEN RETURN pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0); END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  SELECT id_business_customer INTO v_cust FROM public.reservation_transaction
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'debt'
   GROUP BY id_business_customer HAVING SUM(amount_in_base_currency) > 0 ORDER BY MIN(id) LIMIT 1;
  IF v_cust IS NOT NULL THEN
    SELECT debt INTO v_owes FROM public.business_customer WHERE id_business = p_id_business AND id = v_cust FOR UPDATE;
    v_open := public.fn_bill_open_debt(p_id_business, p_id_reservation, v_cust);
    v_take := LEAST(v_rest, v_open, v_owes);
    IF v_take > 0 THEN
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_cust, p_id_staff, p_note);
      r1 := v_take; v_rest := v_rest - v_take;
    END IF;
  END IF;
  v_take := LEAST(v_rest, COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction
                                     WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'write_off'), 0));
  IF v_take > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'write_off', -v_take, 0, p_id_staff, p_note);
    r2 := v_take; v_rest := v_rest - v_take;
  END IF;
  IF v_cust IS NOT NULL AND v_rest > 0 THEN
    v_take := LEAST(v_rest,
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = v_cust AND type = 'debt_write_off'), 0),
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = v_cust AND type = 'debt'), 0));
    IF v_take > 0 THEN
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt_write_off', -v_take, 0, v_cust, p_id_staff, p_note);
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_cust, p_id_staff, p_note);
      r3 := v_take; v_rest := v_rest - v_take;
    END IF;
  END IF;
  IF v_rest > 0 THEN
    IF p_refund_way IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose how the money goes back', 'reservation', p_id_reservation); END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'refund', p_refund_way, -v_rest, 0, p_id_staff, p_note);
  END IF;
  RETURN pg_catalog.jsonb_build_object('debt', r1, 'write_off', r2, 'forgiven', r3, 'refund', v_rest);
END
$$;
ALTER FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_money_back(bigint, bigint, bigint, numeric, public.payment_method, text) FROM PUBLIC;

-- rpc/fn_place_order_line.sql
CREATE OR REPLACE FUNCTION public.fn_place_order_line(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint,
  p_id_product bigint, p_quantity numeric, p_note text, p_customer_number integer,
  p_id_reservation_order_pending bigint, p_id_customer uuid, p_id_reservation_gift_receiver bigint)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_line bigint; v_closed boolean; p public.product%ROWTYPE; v_price numeric; v_cost numeric; v_prep bigint;
  v_avail numeric; v_need numeric; v_take numeric; v_parent bigint; b record;
BEGIN
  IF p_id_reservation_order_pending IS NOT NULL THEN
    SELECT id INTO v_line FROM public.reservation_order
     WHERE id_business = p_id_business AND id_reservation_order_pending = p_id_reservation_order_pending AND NOT is_deleted;
    IF FOUND THEN RETURN v_line; END IF;
  END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF v_closed THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('cannot add order line to discharged reservation %s.%s', p_id_business, p_id_reservation),
      'reservation', p_id_reservation);
  END IF;
  IF p_id_reservation_gift_receiver IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation
     WHERE id_business = p_id_business AND id = p_id_reservation_gift_receiver FOR UPDATE;
    IF NOT FOUND OR v_closed THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('the gift receiver''s bill %s is closed', p_id_reservation_gift_receiver),
        'reservation', p_id_reservation_gift_receiver);
    END IF;
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN orders above every number, so "<= 0" alone lets it through)
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  -- product before any batch, so two sales queue and a delivery cannot add a batch in the middle of one
  SELECT * INTO p FROM public.product WHERE id_business = p_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF NOT p.is_prepared THEN
    PERFORM 1 FROM public.product_finish WHERE id_business = p_id_business AND id_product = p_id_product AND item_left > 0
      ORDER BY id FOR UPDATE;
  END IF;
  IF p.is_deleted OR NOT p.is_active THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold now', p_id_product), 'product', p_id_product);
  END IF;
  SELECT price INTO v_price FROM public.product_price WHERE id_business = p_id_business AND id_product = p_id_product FOR SHARE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('PRICE_MISSING', pg_catalog.format('product %s has no price', p_id_product), 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_amount(pg_catalog.round(p_quantity * v_price, 3), 'product', p_id_product);   -- the line's value (NUMBER LIMIT RULE, 0144)

  IF p.is_prepared THEN
    SELECT id, cost INTO v_prep, v_cost FROM public.product_prep WHERE id_business = p_id_business AND id_product = p_id_product;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('COST_MISSING', pg_catalog.format('prepared product %s has no cost', p_id_product), 'product', p_id_product);
    END IF;
    PERFORM public.fn_check_amount(pg_catalog.round(p_quantity * v_cost, 3), 'product', p_id_product);
    INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note,
      customer_number, id_staff, id_customer, id_product_prep, id_menu, id_reservation_order_pending, id_reservation_gift_receiver)
    VALUES (p_id_business, p_id_reservation, p_id_product, p_quantity, v_cost, v_price, p_note, p_customer_number, p_id_staff,
      p_id_customer, v_prep, p.id_menu, p_id_reservation_order_pending, p_id_reservation_gift_receiver)
    RETURNING id INTO v_parent;
    RETURN v_parent;
  END IF;

  v_avail := COALESCE((SELECT SUM(item_left) FROM public.product_finish
                        WHERE id_business = p_id_business AND id_product = p_id_product), 0);
  IF v_avail < p_quantity THEN
    PERFORM public.fn_raise('INSUFFICIENT_STOCK',
      pg_catalog.format('insufficient stock for product %s: requested %s, available %s', p_id_product, p_quantity, v_avail),
      'product', p_id_product);
  END IF;
  v_need := p_quantity;
  FOR b IN SELECT id, item_left, cost_base FROM public.product_finish
            WHERE id_business = p_id_business AND id_product = p_id_product AND item_left > 0
            ORDER BY expiry_date ASC NULLS LAST, created_at ASC, id ASC
  LOOP
    EXIT WHEN v_need <= 0;
    v_take := LEAST(v_need, b.item_left);
    PERFORM public.fn_check_amount(pg_catalog.round(v_take * b.cost_base, 3), 'product_finish', b.id);
    INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note,
      customer_number, id_staff, id_customer, id_product_finish, parent_order_id, is_printed, id_menu,
      id_reservation_order_pending, id_reservation_gift_receiver)
    VALUES (p_id_business, p_id_reservation, p_id_product, v_take, b.cost_base, v_price, p_note, p_customer_number, p_id_staff,
      p_id_customer, b.id, v_parent, v_parent IS NOT NULL, p.id_menu,
      CASE WHEN v_parent IS NULL THEN p_id_reservation_order_pending END, p_id_reservation_gift_receiver)
    RETURNING id INTO v_line;
    INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff)
    VALUES (p_id_business, b.id, 'sold', v_take, v_line, NULL);
    v_parent := COALESCE(v_parent, v_line);
    v_need := v_need - v_take;
  END LOOP;
  RETURN v_parent;
END
$$;
ALTER FUNCTION public.fn_place_order_line(bigint, bigint, bigint, bigint, numeric, text, integer, bigint, uuid, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_place_order_line(bigint, bigint, bigint, bigint, numeric, text, integer, bigint, uuid, bigint) FROM PUBLIC;

-- rpc/fn_reconcile_fix.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_fix(p_id_business bigint, p_kind text, p_id bigint)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_old jsonb; v_true jsonb; v_table text;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  PERFORM pg_catalog.set_config('app.reconcile', 'on', true);
  IF p_kind = 'batch' THEN
    PERFORM 1 FROM public.product WHERE id_business = p_id_business
      AND id = (SELECT id_product FROM public.product_finish WHERE id_business = p_id_business AND id = p_id) FOR UPDATE;
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product_finish x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'product_finish', p_id);
      RETURN false;
    END IF;
    UPDATE public.product_finish SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'product_finish';
  ELSIF p_kind = 'product' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'product', p_id);
      RETURN false;
    END IF;
    UPDATE public.product SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'product';
  ELSIF p_kind = 'bill' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'profit', x.profit, 'final_total', x.final_total, 'final_profit', x.final_profit, 'paid', x.paid) INTO v_old FROM public.reservation x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF (SELECT is_discharged FROM public.reservation WHERE id_business = p_id_business AND id = p_id) AND (v_true ->> 'final_total') <> (v_true ->> 'paid') THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'reservation', p_id);
      RETURN false;
    END IF;
    UPDATE public.reservation SET total = (v_true ->> 'total')::numeric, profit = (v_true ->> 'profit')::numeric, final_total = (v_true ->> 'final_total')::numeric, final_profit = (v_true ->> 'final_profit')::numeric, paid = (v_true ->> 'paid')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'reservation';
  ELSIF p_kind = 'invoice' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'total_base', x.total_base, 'final_total', x.final_total, 'final_total_base', x.final_total_base, 'amount_paid', x.amount_paid, 'amount_paid_base', x.amount_paid_base) INTO v_old FROM public.invoice x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'invoice', p_id);
      RETURN false;
    END IF;
    UPDATE public.invoice SET total = (v_true ->> 'total')::numeric, total_base = (v_true ->> 'total_base')::numeric, final_total = (v_true ->> 'final_total')::numeric, final_total_base = (v_true ->> 'final_total_base')::numeric, amount_paid = (v_true ->> 'amount_paid')::numeric, amount_paid_base = (v_true ->> 'amount_paid_base')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'invoice';
  ELSIF p_kind = 'supplier_summary' THEN
    SELECT pg_catalog.jsonb_build_object('total_due', x.total_due, 'total_due_base', x.total_due_base) INTO v_old FROM public.business_supplier_summary x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_supplier_summary', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_supplier_summary SET total_due = (v_true ->> 'total_due')::numeric, total_due_base = (v_true ->> 'total_due_base')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'business_supplier_summary';
  ELSIF p_kind = 'summary' THEN
    SELECT pg_catalog.jsonb_build_object('balance', x.balance, 'tips', x.tips, 'debt', x.debt, 'customer_debt', x.customer_debt) INTO v_old FROM public.business_summary x WHERE x.id_business = p_id_business AND x.id_currency = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_summary', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_summary SET balance = (v_true ->> 'balance')::numeric, tips = (v_true ->> 'tips')::numeric, debt = (v_true ->> 'debt')::numeric, customer_debt = (v_true ->> 'customer_debt')::numeric WHERE id_business = p_id_business AND id_currency = p_id;
    v_table := 'business_summary';
  ELSIF p_kind = 'customer' THEN
    SELECT pg_catalog.jsonb_build_object('debt', x.debt) INTO v_old FROM public.business_customer x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_customer', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_customer SET debt = (v_true ->> 'debt')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'business_customer';
  ELSE
    RETURN false;
  END IF;
  PERFORM public.fn_log(p_id_business, v_table, p_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'new_value', v_true), NULL, NULL);
  PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CACHE_CORRECTED', pg_catalog.format('%s %s corrected by the nightly recount', v_table, p_id),
    pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'warning', v_table, p_id);
  RETURN true;
END
$$;
ALTER FUNCTION public.fn_reconcile_fix(bigint, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_fix(bigint, text, bigint) FROM PUBLIC;

-- rpc/fn_reconcile_truth.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_truth(p_id_business bigint, p_kind text, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v jsonb; v_tot numeric; v_cost numeric; dsc public.reservation_discount%ROWTYPE; idsc public.invoice_discount%ROWTYPE;
  i public.invoice%ROWTYPE; v_fin numeric; v_paid numeric; v_base numeric; v_cur bigint;
BEGIN
  IF p_kind = 'batch' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', pf.quantity - COALESCE((SELECT SUM(m.quantity) FROM public.product_finish_movement m
             WHERE m.id_business = pf.id_business AND m.id_product_finish = pf.id), 0)) INTO v
      FROM public.product_finish pf WHERE pf.id_business = p_id_business AND pf.id = p_id;
  ELSIF p_kind = 'product' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', COALESCE((SELECT SUM(pf.item_left) FROM public.product_finish pf
             WHERE pf.id_business = p.id_business AND pf.id_product = p.id), 0)) INTO v
      FROM public.product p WHERE p.id_business = p_id_business AND p.id = p_id;
  ELSIF p_kind = 'bill' THEN
    SELECT COALESCE(SUM(pg_catalog.round(quantity * price_sell, 3)), 0), COALESCE(SUM(pg_catalog.round(quantity * price_buy, 3)), 0)
      INTO v_tot, v_cost FROM public.reservation_order WHERE id_business = p_id_business AND id_reservation = p_id AND NOT is_deleted;
    SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = p_id_business AND id_reservation = p_id;
    v_fin := public.discount_applied(v_tot, dsc.type, dsc.value);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'profit', v_tot - v_cost, 'final_total', v_fin, 'final_profit', v_fin - v_cost,
      'paid', COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                         AND id_reservation = p_id AND type IN ('payment', 'refund', 'write_off', 'debt')), 0));
  ELSIF p_kind = 'invoice' THEN
    SELECT * INTO i FROM public.invoice WHERE id_business = p_id_business AND id = p_id;
    SELECT * INTO idsc FROM public.invoice_discount WHERE id_business = p_id_business AND id_invoice = p_id;
    -- BATCH TOTAL RULE: each batch at its total_cost; its returns as one rounding of the net units
    -- (a reversal counts negative), the same figure fn_invoice_apply_stock keeps. total_base stays
    -- each movement's own ROUND(units × cost_base).
    SELECT COALESCE(SUM(pf.total_cost), 0) - COALESCE(SUM(r.ret), 0),
           COALESCE(SUM(pg_catalog.round(pf.quantity * pf.cost_base, 3)), 0) - COALESCE(SUM(r.ret_base), 0)
      INTO v_tot, v_cost
      FROM public.product_finish pf
      LEFT JOIN LATERAL (SELECT pg_catalog.round(COALESCE(SUM(m.quantity), 0) * pf.total_cost / pf.quantity, 3) ret,
                                COALESCE(SUM(pg_catalog.round(m.quantity * pf.cost_base, 3)), 0) ret_base
                           FROM public.product_finish_movement m WHERE m.id_business = pf.id_business AND m.id_product_finish = pf.id
                            AND m.type = 'returned_to_supplier') r ON true
     WHERE pf.id_business = p_id_business AND pf.id_invoice = p_id;
    v_fin := public.discount_applied(v_tot, idsc.type, idsc.value);
    v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_invoice = p_id), 0);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'total_base', v_cost, 'final_total', v_fin,
      'final_total_base', public.fn_to_base(v_fin, i.exchange_rate), 'amount_paid', v_paid,
      'amount_paid_base', public.fn_to_base(v_paid, i.exchange_rate));
  ELSIF p_kind = 'supplier_summary' THEN
    SELECT pg_catalog.jsonb_build_object(
      'total_due', COALESCE((SELECT SUM(final_total - amount_paid) FROM public.invoice iv WHERE iv.id_business = s.id_business
                              AND iv.id_supplier = s.id_supplier AND iv.id_currency = s.id_currency), 0),
      'total_due_base', COALESCE((SELECT SUM(final_total_base - amount_paid_base) FROM public.invoice iv WHERE iv.id_business = s.id_business
                              AND iv.id_supplier = s.id_supplier AND iv.id_currency = s.id_currency), 0)) INTO v
      FROM public.business_supplier_summary s WHERE s.id_business = p_id_business AND s.id = p_id;
  ELSIF p_kind = 'summary' THEN
    v_cur := p_id;
    SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
    v := pg_catalog.jsonb_build_object(
      'balance', COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = v_cur
                             AND type IN ('payment', 'refund', 'debt_payment', 'tip') AND payment_method = 'cash'), 0)
               + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = v_cur), 0)
               - COALESCE((SELECT SUM(amount) FROM public.expenditure WHERE id_business = p_id_business AND id_currency = v_cur AND payment_method = 'cash'), 0)
               - COALESCE((SELECT SUM(amount) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_currency = v_cur
                             AND type IN ('payment', 'refund') AND payment_method = 'cash'), 0),
      'tips', COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = v_cur AND type = 'tip'), 0)
            + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = v_cur AND is_tip_payout), 0),
      'debt', COALESCE((SELECT SUM(total_due) FROM public.business_supplier_summary WHERE id_business = p_id_business AND id_currency = v_cur), 0),
      'customer_debt', CASE WHEN v_cur = v_base THEN COALESCE((SELECT SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency ELSE -amount_in_base_currency END)
            FROM public.reservation_transaction WHERE id_business = p_id_business AND type IN ('debt', 'debt_payment', 'debt_write_off')), 0) ELSE 0 END);
  ELSIF p_kind = 'customer' THEN
    v := pg_catalog.jsonb_build_object('debt', COALESCE((SELECT SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency ELSE -amount_in_base_currency END)
           FROM public.reservation_transaction WHERE id_business = p_id_business AND id_business_customer = p_id
            AND type IN ('debt', 'debt_payment', 'debt_write_off')), 0));
  END IF;
  RETURN v;
END
$$;
ALTER FUNCTION public.fn_reconcile_truth(bigint, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_truth(bigint, text, bigint) FROM PUBLIC;

-- rpc/fn_take_payment.sql
DROP FUNCTION public.fn_take_payment(bigint, bigint, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint);
CREATE FUNCTION public.fn_take_payment(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_change_amount numeric, p_change_id_currency bigint,
  p_tip_amount numeric, p_keep_change boolean, p_note text, p_pay_for numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  r public.reservation%ROWTYPE; v_pay numeric := p_amount; v_tip numeric := COALESCE(p_tip_amount, 0);
  v_change numeric := COALESCE(p_change_amount, 0); v_ccur bigint := COALESCE(p_change_id_currency, p_id_currency);
  v_left numeric; v_target numeric; v_cbase numeric := 0; v_rate numeric;
  v_pay_id bigint; v_change_id bigint; v_tip_id bigint;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR v_change < 0 OR v_tip < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0, change and tip 0 or more', 'reservation', p_id_reservation);
  END IF;
  -- NUMBER LIMIT RULE (0144): before any arithmetic on them
  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  PERFORM public.fn_check_amount(v_change, 'reservation', p_id_reservation);
  PERFORM public.fn_check_amount(v_tip, 'reservation', p_id_reservation);
  -- what this money pays for (0232): only to split keep the change, and above 0
  IF p_pay_for IS NOT NULL THEN
    IF NOT COALESCE(p_keep_change, false) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'what this money pays for goes only with keep the change', 'reservation', p_id_reservation);
    END IF;
    IF p_pay_for <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'what this money pays for must be more than 0', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(p_pay_for, 'reservation', p_id_reservation);
  END IF;
  -- keep the change goes with change given back (0229: "give 200 back, keep the rest"), never with a tip typed apart
  IF p_payment_method IS NULL OR (COALESCE(p_keep_change, false) AND v_tip > 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method, and either keep the change or type a tip', 'reservation', p_id_reservation);
  END IF;
  -- CHANGE GIVEN BACK RULE (0096): change is cash out of the drawer, so it is given only for cash handed over. A card or
  -- transfer is charged the exact amount. Why: "$100 by card, 116,000 IQD change" took cash out for a card never swiped.
  IF v_change > 0 AND p_payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', 'change is given back only for a cash payment; charge the card the exact amount',
      'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_change > 0 THEN
    PERFORM 1 FROM public.currency WHERE id_business = p_id_business AND id = v_ccur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', v_ccur), 'currency', v_ccur);
    END IF;
  END IF;
  -- change in another currency, in the base: the payment covers what is left plus it (the rounding cap aims there too)
  IF v_change > 0 AND v_ccur <> p_id_currency THEN
    v_cbase := public.fn_to_base(v_change, public.fn_current_rate(p_id_business, v_ccur));
    -- change worth as much as the money handed over or more, both at the owner's rates, is refused (0230): the table's
    -- trg_reservation_transaction_change_cash holds it too. Why: "$1 cash, 100,000 IQD change" took cash from the drawer.
    IF v_cbase >= public.fn_to_base(p_amount, public.fn_current_rate(p_id_business, p_id_currency)) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF COALESCE(p_keep_change, false) THEN
    v_left := r.final_total - r.paid;
    -- the part of the bill this money pays for (0232): the rest goes on a debt, a write-off or another payer. More than is
    -- left now means the cashier saw an older bill (another tablet paid meanwhile): refused, so the extra is never
    -- counted against the wrong amount. Example: 21,500 typed for Sara's share, but Omar paid 15,000 on the other tablet.
    IF p_pay_for IS NOT NULL THEN
      IF p_pay_for > v_left THEN
        PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('only %s is left to pay now, not %s: look at the bill again', v_left, p_pay_for),
          'reservation', p_id_reservation);
      END IF;
      v_left := p_pay_for;
    END IF;
    IF v_left <= 0 THEN
      -- nothing left to pay: all of it is the tip, and no change comes out of a tip
      IF v_change > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'nothing is left to pay on this bill: give no change, the money is a tip', 'reservation', p_id_reservation);
      END IF;
      v_pay := 0; v_tip := p_amount;
    ELSE
      -- TIP RULE: the payment covers what is left plus the change given back (0229); the rest of what was handed over is the tip
      -- (change in the same currency is netted from the payment below, so here it is only taken off what was handed over)
      v_target := v_left + v_cbase;
      v_rate := public.fn_current_rate(p_id_business, p_id_currency);
      IF public.fn_to_base(p_amount - CASE WHEN v_ccur = p_id_currency THEN v_change ELSE 0 END, v_rate) > v_target THEN
        -- the smallest amount in this currency, in steps of 0.01 (CENT STEP RULE, 0242), that covers the target; the rest
        -- is the tip. Example: 65,000 IQD left at 1,310, $60 handed over: payment $49.62, tip $10.38.
        v_pay := pg_catalog.ceil(v_target / v_rate * 100) / 100;
        WHILE v_pay > 0.01 AND public.fn_to_base(v_pay - 0.01, v_rate) >= v_target LOOP v_pay := v_pay - 0.01; END LOOP;
        WHILE public.fn_to_base(v_pay, v_rate) < v_target LOOP v_pay := v_pay + 0.01; END LOOP;
        IF v_ccur = p_id_currency THEN v_pay := v_pay + v_change; END IF;   -- handed over = payment + change + tip
        v_pay := LEAST(v_pay, p_amount);
        v_tip := p_amount - v_pay;
      END IF;
    END IF;
  END IF;
  IF v_change > 0 AND v_ccur = p_id_currency THEN
    -- the same currency: one payment row of what stays (CHANGE GIVEN BACK RULE)
    v_pay := v_pay - v_change;
    v_change := 0;
    IF v_pay <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the change must be less than the money handed over', 'reservation', p_id_reservation);
    END IF;
  END IF;

  IF v_pay > 0 THEN
    IF r.is_discharged THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    -- for this one row the rounding cap aims at what is left plus the change in another currency (fill_base, 0229)
    PERFORM pg_catalog.set_config('app.payment_change_base', v_cbase::text, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'payment', p_payment_method, v_pay, 0, p_id_staff, p_note)
    RETURNING id INTO v_pay_id;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
  END IF;
  IF v_change > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      is_change, id_payment_transaction, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_ccur, 1, 'refund', 'cash', true, v_pay_id, -v_change, 0, p_id_staff, 'change')
    RETURNING id INTO v_change_id;
  END IF;
  IF v_tip > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, p_id_currency, 1, 'tip', p_payment_method, v_tip, 0, p_id_staff, p_note)
    RETURNING id INTO v_tip_id;
  END IF;
  RETURN pg_catalog.jsonb_build_object('payment', v_pay_id, 'change', v_change_id, 'tip', v_tip_id);
END
$$;
ALTER FUNCTION public.fn_take_payment(bigint, bigint, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_take_payment(bigint, bigint, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) FROM PUBLIC;

-- rpc/fn_to_base.sql
DROP FUNCTION public.fn_to_base(bigint, numeric, integer, integer);
CREATE FUNCTION public.fn_to_base(p_amount numeric, p_rate numeric)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount * p_rate, 3)
$$;
ALTER FUNCTION public.fn_to_base(numeric, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_to_base(numeric, numeric) FROM PUBLIC;

-- rpc/list_currencies.sql
CREATE OR REPLACE FUNCTION public.list_currencies(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_sort IS NULL OR p_sort NOT IN ('code', 'symbol', 'rate') OR p_descending IS NULL
     OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH shown AS (
    SELECT c.id, c.code::text AS code, c.symbol::text AS symbol, c.is_base, c.is_active,
           CASE WHEN NOT c.is_base THEN (SELECT r.rate FROM public.exchange_rate r
                                          WHERE r.id_business = c.id_business AND r.id_currency_from = c.id
                                            AND r.id_currency_to = (SELECT b.id FROM public.currency b WHERE b.id_business = c.id_business AND b.is_base)) END AS rate
      FROM public.currency c
     WHERE c.id_business = l.o_id_business
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; no rate always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'code' THEN code WHEN 'symbol' THEN symbol END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'code' THEN code WHEN 'symbol' THEN symbol END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'rate' THEN rate END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'rate' THEN rate END END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'code', code, 'symbol', symbol,
              'is_base', is_base, 'is_active', is_active, 'rate', rate) ORDER BY n) FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_currencies(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_currencies(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_currencies(text, boolean, integer) TO authenticated;

-- rpc/list_stock.sql
CREATE OR REPLACE FUNCTION public.list_stock(p_filter text, p_search text, p_sort text, p_descending boolean, p_language text,
  p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_costs boolean; v_pat text; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_filter IS NULL OR p_filter NOT IN ('all', 'in', 'out') OR p_sort IS NULL
     OR p_sort NOT IN ('name', 'section', 'left', 'cost', 'value', 'expiry') OR p_language IS NULL
     OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known filter, sort and language, a search of at most 100 characters, an offset of 0 to 100,000',
      NULL, NULL);
  END IF;
  -- the same people read_costs('batch') answers; the order alone would tell which product costs most (COST READ RULE)
  v_costs := public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'receive_stock');
  IF p_sort IN ('cost', 'value') AND NOT v_costs THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission view_reports or receive_stock needed to sort by cost', 'staff', l.o_id_staff);
  END IF;
  -- the typed text matches anywhere in the name, in any language; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH live AS (   -- the batches that still hold some: the bar, the soonest expiry, the value
    SELECT f.id_product, pg_catalog.sum(f.quantity) AS held, pg_catalog.sum(f.item_left) AS left_live, pg_catalog.count(*) AS batches,
           pg_catalog.min(f.expiry_date) AS expiry, pg_catalog.round(pg_catalog.sum(f.item_left * f.cost_base), 3) AS value
      FROM public.product_finish f
     WHERE f.id_business = l.o_id_business AND f.item_left > 0
     GROUP BY f.id_product
  ), found AS (
    SELECT p.id, p.name, m.name AS section, p.unit, p.is_active, p.item_left AS left_now,
           COALESCE(LEAST(1, lv.left_live / NULLIF(lv.held, 0)), 0) AS share, COALESCE(lv.batches, 0) AS batches,
           lv.expiry, CASE WHEN v_costs THEN COALESCE(lv.value, 0) END AS value,
           CASE WHEN v_costs AND lv.left_live > 0 THEN pg_catalog.round(lv.value / lv.left_live, 3) END AS cost_each,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort,
           COALESCE(NULLIF(m.name ->> p_language, ''), NULLIF(m.name ->> 'ar', ''), NULLIF(m.name ->> 'en', ''),
                    NULLIF(m.name ->> 'syr', ''), m.name ->> 'ku') AS section_sort
      FROM public.product p
      JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
      LEFT JOIN live lv ON lv.id_product = p.id
     WHERE p.id_business = l.o_id_business AND NOT p.is_prepared AND NOT p.is_deleted
       AND (v_pat IS NULL OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(p.name) n WHERE n.value ILIKE v_pat))
  ), shown AS (
    SELECT * FROM found WHERE p_filter = 'all' OR (p_filter = 'in') = (left_now > 0)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'left' THEN left_now WHEN 'cost' THEN cost_each WHEN 'value' THEN value END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'left' THEN left_now WHEN 'cost' THEN cost_each WHEN 'value' THEN value END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'expiry' THEN expiry END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'expiry' THEN expiry END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'section', section, 'unit', unit,
              'is_active', is_active, 'left', left_now, 'share', share, 'batches', batches, 'expiry', expiry, 'cost_each', cost_each,
              'value', value) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM found),
              'in', (SELECT pg_catalog.count(*) FROM found WHERE left_now > 0), 'out', (SELECT pg_catalog.count(*) FROM found WHERE left_now <= 0)),
    'batches', (SELECT COALESCE(pg_catalog.sum(batches), 0) FROM shown),
    'value', CASE WHEN v_costs THEN (SELECT COALESCE(pg_catalog.sum(value), 0) FROM shown) END,
    'costs_seen', v_costs)
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_stock(text, text, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_stock(text, text, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_stock(text, text, text, boolean, text, integer) TO authenticated;

-- rpc/receive_stock.sql
DROP FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date);
CREATE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost numeric, p_source public.batch_source,
  p_id_invoice bigint DEFAULT NULL, p_expiry_date date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; p public.product%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock', pg_catalog.jsonb_build_object(
    'p', p_id_product, 'q', p_quantity, 'c', p_total_cost, 's', p_source, 'i', p_id_invoice, 'e', p_expiry_date));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND OR p.is_deleted THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF p.is_prepared THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product', p_id_product);
  IF p_source IS NULL OR (p_source = 'purchase') <> (p_id_invoice IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a purchase needs its invoice; in-house production has none', 'product', p_id_product);
  END IF;
  IF p_id_invoice IS NOT NULL THEN
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
  END IF;
  -- cost and cost_base are derived from the total by trg_product_finish_set_cost_base (BATCH TOTAL RULE)
  INSERT INTO public.product_finish (id_business, id_product, source, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
  VALUES (l.o_id_business, p_id_product, p_source, p_id_invoice, p_quantity, 0, p_total_cost, 0, 0, p_expiry_date)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_product', p_id_product, 'quantity', p_quantity, 'total_cost', p_total_cost, 'source', p_source, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_product_finish', v_id));
END
$$;
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date) TO authenticated;

-- rpc/record_add_take_money.sql
DROP FUNCTION public.record_add_take_money(uuid, bigint, bigint, boolean, text);
CREATE FUNCTION public.record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cash_drawer');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_add_take_money', pg_catalog.jsonb_build_object('a', p_amount, 'c', p_id_currency, 't', p_is_tip_payout));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'add_take_money', NULL);

  IF p_amount IS NULL OR p_amount = 0 OR (COALESCE(p_is_tip_payout, false) AND p_amount > 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an amount that is not 0; handing out tips takes money out', 'add_take_money', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, note)
  VALUES (l.o_id_business, p_id_currency, 1, l.o_id_staff, p_amount, 0, COALESCE(p_is_tip_payout, false), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'is_tip_payout', p_is_tip_payout), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) TO authenticated;

-- rpc/record_debt_payment.sql
DROP FUNCTION public.record_debt_payment(uuid, bigint, bigint, bigint, bigint, public.payment_method, text);
CREATE FUNCTION public.record_debt_payment(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_debt_payment', pg_catalog.jsonb_build_object(
    'bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the amount must be more than 0', 'business_customer', p_id_business_customer);
  END IF;
  IF p_payment_method IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a payment method', 'business_customer', p_id_business_customer);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, p_id_currency, 1, 'debt_payment', p_payment_method, p_amount, 0, p_id_business_customer,
    l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_payment', 'amount', p_amount, 'id_currency', p_id_currency, 'id_business_customer', p_id_business_customer), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_debt_payment(uuid, bigint, bigint, numeric, bigint, public.payment_method, text) TO authenticated;

-- rpc/record_expenditure.sql
DROP FUNCTION public.record_expenditure(uuid, bigint, bigint, bigint, public.payment_method, bigint, text, text);
CREATE FUNCTION public.record_expenditure(p_request_key uuid, p_id_expenditure_type bigint, p_amount numeric, p_id_currency bigint,
  p_payment_method public.payment_method, p_id_staff_receiver bigint DEFAULT NULL, p_recipient_name text DEFAULT NULL,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_expenditure', pg_catalog.jsonb_build_object('t', p_id_expenditure_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'r', p_id_staff_receiver, 'n', p_recipient_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'expenditure', NULL);

  PERFORM 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND id = p_id_expenditure_type AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'expense type not found', 'expenditure_type', p_id_expenditure_type); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'expenditure', NULL); END IF;
  IF p_payment_method IS NULL OR (p_id_staff_receiver IS NULL AND NULLIF(pg_catalog.btrim(p_recipient_name), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how it was paid and who got the money', 'expenditure', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  IF p_id_staff_receiver IS NOT NULL THEN
    PERFORM 1 FROM public.staff WHERE id_business = l.o_id_business AND id = p_id_staff_receiver;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff_receiver); END IF;
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, id_staff_receiver, recipient_name, note)
  VALUES (l.o_id_business, p_id_expenditure_type, p_id_currency, 1, p_amount, 0, p_payment_method, l.o_id_staff, p_id_staff_receiver,
    NULLIF(pg_catalog.btrim(p_recipient_name), ''), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'type', p_id_expenditure_type), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) TO authenticated;

-- rpc/record_invoice_payment.sql
DROP FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, bigint, bigint, public.payment_method, text);
CREATE FUNCTION public.record_invoice_payment(p_request_key uuid, p_id_invoice bigint, p_type public.invoice_transaction_type, p_amount numeric,
  p_id_currency bigint, p_payment_method public.payment_method, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_supplier bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('pay_suppliers');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_invoice_payment', pg_catalog.jsonb_build_object(
    'i', p_id_invoice, 't', p_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'invoice', NULL);
  SELECT id_supplier INTO v_supplier FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'invoice', p_id_invoice);
  END IF;
  IF p_type IS NULL OR (p_type = 'write_off') <> (p_payment_method IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a payment or refund needs a method; a write-off has none', 'invoice', p_id_invoice);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, amount_in_invoice_currency, id_staff, note)
  VALUES (l.o_id_business, v_supplier, p_id_invoice, p_id_currency, 1, p_type, p_payment_method,
    CASE WHEN p_type = 'refund' THEN -p_amount ELSE p_amount END, 0, 0, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'invoice_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_invoice', p_id_invoice, 'type', p_type, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, numeric, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, numeric, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_invoice_payment(uuid, bigint, public.invoice_transaction_type, numeric, bigint, public.payment_method, text) TO authenticated;

-- rpc/record_payment.sql
DROP FUNCTION public.record_payment(uuid, bigint, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, text, bigint);
CREATE FUNCTION public.record_payment(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_id_currency bigint,
  p_payment_method public.payment_method, p_change_amount numeric DEFAULT 0, p_change_id_currency bigint DEFAULT NULL,
  p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false, p_note text DEFAULT NULL, p_pay_for numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_res jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'pf', p_pay_for));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  v_res := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency, p_payment_method,
    p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note, p_pay_for);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('payment', v_res, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_res);
END
$$;
ALTER FUNCTION public.record_payment(uuid, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_payment(uuid, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_payment(uuid, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) TO authenticated;

-- rpc/refund_bill.sql
DROP FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text);
CREATE FUNCTION public.refund_bill(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; r public.reservation%ROWTYPE; v_back jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_bill',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'a', p_amount, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF NOT r.is_discharged OR p_amount IS NULL OR p_amount <= 0 OR p_amount > r.final_total THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'refund_bill is for a closed bill, at most its total; an open bill gets a discount', 'reservation', p_id_reservation);
  END IF;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (trg_reservation_discount_guard)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
  VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, 'amount', (r.total - r.final_total) + p_amount)
  ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = 'amount', value = EXCLUDED.value, id_staff = EXCLUDED.id_staff;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_refund_way, p_note);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'refund_bill', p_amount, 'money_back', v_back, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text) TO authenticated;

-- rpc/return_items.sql
CREATE OR REPLACE FUNCTION public.return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; it jsonb; v_line bigint; v_qty numeric; v_total numeric; v_keep numeric; v_take numeric;
  row_ record; v_new bigint; v_parent bigint; r public.reservation%ROWTYPE; v_back jsonb;
  v_old_total numeric; v_dsc_old numeric; v_dsc_new numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'return_items',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_items, 'b', p_back_to_stock, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT total INTO v_old_total FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back', 'reservation', p_id_reservation);
  END IF;
  -- REQUEST VALIDATION RULE (0193): each item an object with a whole-number line and a number quantity; before 0193 a line
  -- written as text failed with a raw error ("Something went wrong") instead of saying what is wrong
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
              WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(e ->> 'id_reservation_order', '') !~ '^[0-9]{1,18}$'
                 OR pg_catalog.jsonb_typeof(e -> 'quantity') IS DISTINCT FROM 'number') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back, each with how many', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id IN (
     SELECT ro.id_product FROM public.reservation_order ro
      WHERE ro.id_business = l.o_id_business AND ro.id_reservation = p_id_reservation AND ro.parent_order_id IS NULL
        AND ro.id IN (SELECT (e ->> 'id_reservation_order')::bigint FROM pg_catalog.jsonb_array_elements(p_items) e))
   ORDER BY p.id FOR UPDATE;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (its line and discount guards)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    v_line := (it ->> 'id_reservation_order')::bigint;
    v_qty := (it ->> 'quantity')::numeric;
    PERFORM public.fn_check_quantity(v_qty, 'reservation_order', v_line);   -- NUMBER LIMIT RULE (0144)
    PERFORM 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) ORDER BY id FOR UPDATE;
    SELECT SUM(quantity) INTO v_total FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) AND NOT is_deleted
       AND EXISTS (SELECT 1 FROM public.reservation_order p WHERE p.id_business = l.o_id_business AND p.id = v_line AND p.parent_order_id IS NULL AND NOT p.is_deleted);
    IF v_total IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('line %s not found on this bill', v_line), 'reservation_order', v_line); END IF;
    IF v_qty IS NULL OR v_qty <= 0 OR v_qty > v_total THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s holds %s', v_line, v_total), 'reservation_order', v_line);
    END IF;
    v_keep := v_total - v_qty;
    -- the whole line leaves the bill; its stock goes back (or, for a full return of used goods, stays out as damage)
    UPDATE public.reservation_order SET is_deleted = true, is_wasted = (v_keep = 0 AND NOT COALESCE(p_back_to_stock, true)),
           deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = v_line;
    v_parent := NULL;
    FOR row_ IN SELECT * FROM public.reservation_order WHERE id_business = l.o_id_business AND (id = v_line OR parent_order_id = v_line) ORDER BY id LOOP
      v_take := LEAST(v_keep, row_.quantity);
      IF v_take > 0 THEN   -- the kept units go back on the bill from the same batch, at that batch's own cost
        INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note, customer_number,
          id_staff, id_customer, id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, id_reservation_gift_receiver)
        VALUES (l.o_id_business, p_id_reservation, row_.id_product, v_take, row_.price_buy, row_.price_sell, row_.note, row_.customer_number,
          row_.id_staff, row_.id_customer, row_.id_product_prep, row_.id_product_finish, v_parent, true, row_.id_menu, row_.id_reservation_gift_receiver)
        RETURNING id INTO v_new;
        v_parent := COALESCE(v_parent, v_new);
        IF row_.id_product_finish IS NOT NULL THEN
          INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order)
          VALUES (l.o_id_business, row_.id_product_finish, 'sold', v_take, v_new);
        END IF;
        v_keep := v_keep - v_take;
      END IF;
      IF v_qty < v_total AND NOT COALESCE(p_back_to_stock, true) AND row_.id_product_finish IS NOT NULL AND row_.quantity - v_take > 0 THEN
        INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff, note)
        VALUES (l.o_id_business, row_.id_product_finish, 'damaged', row_.quantity - v_take, row_.id, l.o_id_staff, 'returned used or broken');
      END IF;
    END LOOP;
  END LOOP;
  -- RETURN DISCOUNT RULE: a fixed discount was given for the items bought together, so it shrinks by the bill's share
  -- (at least 0.001, the table refuses 0; MONEY IS A NUMBER RULE, 0242); a bill that is now 0 keeps it, it is 0 either way. A percent discount already shrinks.
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.total > 0 AND r.total < v_old_total THEN
    SELECT value INTO v_dsc_old FROM public.reservation_discount
     WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'amount';
    IF FOUND THEN
      UPDATE public.reservation_discount
         SET value = GREATEST(pg_catalog.round(v_dsc_old * r.total / v_old_total, 3), 0.001)
       WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
      RETURNING value INTO v_dsc_new;
      SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  -- OPEN BILL RULE: a deposit is a payment. Giving back paid − final_total here would hand it out while the guest is still here.
  IF r.is_discharged THEN
    v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, GREATEST(r.paid - r.final_total, 0), p_refund_way, p_note);
  ELSE
    v_back := pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'return_items', p_items, 'back_to_stock', p_back_to_stock, 'money_back', v_back, 'note', p_note)
    || CASE WHEN v_dsc_new IS NOT NULL THEN pg_catalog.jsonb_build_object('discount',
         pg_catalog.jsonb_build_object('old_value', v_dsc_old, 'new_value', v_dsc_new)) ELSE '{}'::jsonb END, l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) TO authenticated;

-- rpc/set_discount.sql
DROP FUNCTION public.set_discount(bigint, bigint, public.discount_type, bigint);
CREATE FUNCTION public.set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_paid numeric; v_final numeric; v_closed boolean;
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) OR p_type IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice, and a type', NULL, NULL);
  END IF;
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'give_discount' ELSE 'receive_stock' END);
  IF p_value IS NULL OR p_value <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'a discount must be more than 0', NULL, NULL);
  END IF;
  PERFORM public.fn_check_amount(p_value, NULL, NULL);   -- NUMBER LIMIT RULE (0144); a percent is also at most 100, below
  IF p_type = 'percent' AND p_value > 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a percent discount is 1 to 100', NULL, NULL);
  END IF;
  IF p_id_reservation IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    IF v_closed THEN   -- CLOSED BILL RULE (0089): a bill at 0 would keep its total and slip past the balance check
      PERFORM public.fn_raise('BILL_CLOSED', 'a closed bill''s discount changes only through refund_bill', 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
    VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, p_type, p_value)
    ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = EXCLUDED.type, value = EXCLUDED.value, id_staff = EXCLUDED.id_staff
    RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'reservation_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_reservation', p_id_reservation), l.o_id_staff, NULL);
  ELSE
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
    INSERT INTO public.invoice_discount (id_business, id_invoice, type, value)
    VALUES (l.o_id_business, p_id_invoice, p_type, p_value)
    ON CONFLICT (id_business, id_invoice) DO UPDATE SET type = EXCLUDED.type, value = EXCLUDED.value
    RETURNING id INTO v_id;
    SELECT amount_paid, final_total INTO v_paid, v_final FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
    IF v_paid > v_final THEN
      PERFORM public.fn_raise('OVERPAY', pg_catalog.format('invoice %s would be paid %s on a total of %s; record the supplier''s refund first',
        p_id_invoice, v_paid, v_final), 'invoice', p_id_invoice);
    END IF;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) TO authenticated;

-- rpc/set_product_prep_cost.sql
DROP FUNCTION public.set_product_prep_cost(bigint, bigint);
CREATE FUNCTION public.set_product_prep_cost(p_id_product bigint, p_cost numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product AND is_prepared;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('prepared product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF p_cost IS NULL OR p_cost < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a cost is 0 or more', 'product', p_id_product); END IF;
  PERFORM public.fn_check_amount(p_cost, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM 1 FROM public.product_prep WHERE id_business = l.o_id_business AND id_product = p_id_product FOR UPDATE;
  INSERT INTO public.product_prep (id_business, id_product, cost) VALUES (l.o_id_business, p_id_product, p_cost)
  ON CONFLICT (id_business, id_product) DO UPDATE SET cost = EXCLUDED.cost RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_prep', v_id, 'update', pg_catalog.jsonb_build_object('id_product', p_id_product, 'cost', p_cost), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_product_prep_cost(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_prep_cost(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_prep_cost(bigint, numeric) TO authenticated;

-- rpc/set_product_price.sql
DROP FUNCTION public.set_product_price(bigint, bigint);
CREATE FUNCTION public.set_product_price(p_id_product bigint, p_price numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF p_price IS NULL OR p_price < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a price is 0 or more', 'product', p_id_product); END IF;
  PERFORM public.fn_check_amount(p_price, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM 1 FROM public.product_price WHERE id_business = l.o_id_business AND id_product = p_id_product FOR UPDATE;
  INSERT INTO public.product_price (id_business, id_product, price, updated_by_staff, updated_at)
  VALUES (l.o_id_business, p_id_product, p_price, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business, id_product) DO UPDATE SET price = EXCLUDED.price, updated_by_staff = EXCLUDED.updated_by_staff, updated_at = EXCLUDED.updated_at
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_price', v_id, 'update', pg_catalog.jsonb_build_object('id_product', p_id_product, 'price', p_price), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_product_price(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_price(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_price(bigint, numeric) TO authenticated;

-- rpc/update_business_customer.sql
CREATE OR REPLACE FUNCTION public.update_business_customer(p_id_business_customer bigint, p_name text, p_phone_number text, p_note text,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  SELECT pg_catalog.to_jsonb(c) INTO v_old FROM public.business_customer c
   WHERE c.id_business = l.o_id_business AND c.id = p_id_business_customer FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'customer not found', 'business_customer', p_id_business_customer); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true))
     OR EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND phone_number = NULLIF(pg_catalog.btrim(p_phone_number), '')
                  AND NOT is_deleted AND id <> p_id_business_customer) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name and phone; a removed customer is not brought back', 'business_customer', p_id_business_customer);
  END IF;
  IF NOT COALESCE(p_is_deleted, (v_old ->> 'is_deleted')::boolean) AND EXISTS (SELECT 1 FROM public.business_customer
       WHERE id_business = l.o_id_business AND NOT is_deleted AND id <> p_id_business_customer
         AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(p_name))) THEN
    PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: type the full name', 'business_customer', p_id_business_customer);
  END IF;
  IF COALESCE(p_is_deleted, false) AND (v_old ->> 'debt')::numeric > 0 THEN
    PERFORM public.fn_raise('CUSTOMER_HAS_DEBT', 'this customer still owes money', 'business_customer', p_id_business_customer);
  END IF;
  UPDATE public.business_customer SET name = pg_catalog.btrim(p_name), phone_number = NULLIF(pg_catalog.btrim(p_phone_number), ''), note = p_note,
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_business_customer;
  v_id := p_id_business_customer;
  PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old - 'phone_number', 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) TO authenticated;

-- rpc/update_currency.sql
DROP FUNCTION public.update_currency(bigint, text, text, integer, boolean);
CREATE FUNCTION public.update_currency(p_id_currency bigint, p_code text, p_symbol text, p_is_active boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT pg_catalog.to_jsonb(c) INTO v_old FROM public.currency c WHERE c.id_business = l.o_id_business AND c.id = p_id_currency FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency); END IF;
  IF COALESCE(p_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_symbol, '')) = ''
     OR ((v_old ->> 'is_base')::boolean AND NOT COALESCE(p_is_active, true))
     OR EXISTS (SELECT 1 FROM public.currency WHERE id_business = l.o_id_business AND code = p_code AND id <> p_id_currency) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the code and symbol; the base currency is always offered', 'currency', p_id_currency);
  END IF;
  UPDATE public.currency SET code = p_code, symbol = p_symbol, is_active = COALESCE(p_is_active, is_active)
   WHERE id_business = l.o_id_business AND id = p_id_currency;
  v_id := p_id_currency;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'code', p_code), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_currency(bigint, text, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_currency(bigint, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_currency(bigint, text, text, boolean) TO authenticated;

-- rpc/write_off_debt.sql
DROP FUNCTION public.write_off_debt(uuid, bigint, bigint, bigint, text);
CREATE FUNCTION public.write_off_debt(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount numeric, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_base bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'write_off_debt',
    pg_catalog.jsonb_build_object('bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0242): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'customer not found', 'business_customer', p_id_business_customer); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'business_customer', p_id_business_customer); END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
    id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt_write_off', p_amount, 0, p_id_business_customer, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_write_off', 'amount', p_amount, 'id_business_customer', p_id_business_customer, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.write_off_debt(uuid, bigint, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.write_off_debt(uuid, bigint, bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.write_off_debt(uuid, bigint, bigint, numeric, text) TO authenticated;

-- triggers/fn_add_take_money_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_add_take_money_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'add_take_money', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_add_take_money_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_add_take_money_fill_base() FROM PUBLIC;

-- triggers/fn_business_summary_recompute.sql
CREATE OR REPLACE FUNCTION public.fn_business_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d_balance numeric := 0; d_tips numeric := 0; d_debt numeric := 0; d_cdebt numeric := 0;
BEGIN
  IF TG_TABLE_NAME = 'business_supplier_summary' THEN
    d_debt := NEW.total_due - OLD.total_due;
  ELSIF TG_TABLE_NAME = 'reservation_transaction' THEN
    IF NEW.type IN ('payment', 'refund', 'debt_payment', 'tip') AND NEW.payment_method = 'cash' THEN d_balance := NEW.amount; END IF;
    IF NEW.type = 'tip' THEN d_tips := NEW.amount; END IF;
    IF NEW.type = 'debt' THEN d_cdebt := NEW.amount_in_base_currency;
    ELSIF NEW.type IN ('debt_payment', 'debt_write_off') THEN d_cdebt := -NEW.amount_in_base_currency; END IF;
  ELSIF TG_TABLE_NAME = 'invoice_transaction' THEN
    IF NEW.type IN ('payment', 'refund') AND NEW.payment_method = 'cash' THEN d_balance := -NEW.amount; END IF;
  ELSIF TG_TABLE_NAME = 'add_take_money' THEN
    d_balance := NEW.amount;
    IF NEW.is_tip_payout THEN d_tips := NEW.amount; END IF;
  ELSIF TG_TABLE_NAME = 'expenditure' THEN
    IF NEW.payment_method = 'cash' THEN d_balance := -NEW.amount; END IF;
  END IF;
  IF d_balance <> 0 OR d_tips <> 0 OR d_debt <> 0 THEN
    UPDATE public.business_summary SET balance = balance + d_balance, tips = tips + d_tips, debt = debt + d_debt
     WHERE id_business = NEW.id_business AND id_currency = NEW.id_currency;
  END IF;
  IF d_cdebt <> 0 THEN
    UPDATE public.business_summary bs SET customer_debt = bs.customer_debt + d_cdebt
      FROM public.currency c
     WHERE bs.id_business = NEW.id_business AND c.id_business = bs.id_business AND c.id = bs.id_currency AND c.is_base;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_recompute() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_recompute() FROM PUBLIC;

-- triggers/fn_expenditure_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_expenditure_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'expenditure', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_expenditure_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_expenditure_fill_base() FROM PUBLIC;

-- triggers/fn_invoice_apply_stock.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_apply_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; d_total numeric := 0; d_base numeric := 0;
  b public.product_finish%ROWTYPE; v_net numeric; v_old_base numeric; v_new_base numeric;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN                      -- B: a return
    SELECT * INTO b FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
    IF b.id_invoice IS NULL THEN RETURN NULL; END IF;
    -- net includes this movement (AFTER INSERT). The invoice moves by the change in the one rounded share.
    SELECT COALESCE(SUM(quantity), 0) INTO v_net FROM public.product_finish_movement
     WHERE id_business = NEW.id_business AND id_product_finish = NEW.id_product_finish AND type = 'returned_to_supplier';
    d_total := -(pg_catalog.round(v_net * b.total_cost / b.quantity, 3)
               - pg_catalog.round((v_net - NEW.quantity) * b.total_cost / b.quantity, 3));
    d_base  := -pg_catalog.round(NEW.quantity * b.cost_base, 3);
    v_biz := NEW.id_business; v_inv := b.id_invoice;
  ELSIF TG_OP = 'INSERT' THEN                                             -- A: batch saved
    d_total := NEW.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base, 3);
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  ELSIF TG_OP = 'DELETE' THEN                                             -- A: batch deleted
    d_total := -OLD.total_cost;
    d_base  := -pg_catalog.round(OLD.quantity * OLD.cost_base, 3);
    v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE                                                                    -- C: corrected batch
    SELECT COALESCE(SUM(quantity), 0),
           COALESCE(SUM(pg_catalog.round(quantity * OLD.cost_base, 3)), 0),
           COALESCE(SUM(pg_catalog.round(quantity * NEW.cost_base, 3)), 0)
      INTO v_net, v_old_base, v_new_base FROM public.product_finish_movement
     WHERE id_business = NEW.id_business AND id_product_finish = NEW.id AND type = 'returned_to_supplier';
    d_total := NEW.total_cost - OLD.total_cost
             + pg_catalog.round(v_net * OLD.total_cost / OLD.quantity, 3)
             - pg_catalog.round(v_net * NEW.total_cost / NEW.quantity, 3);
    d_base := pg_catalog.round(NEW.quantity * NEW.cost_base, 3)
            - pg_catalog.round(OLD.quantity * OLD.cost_base, 3)
            + v_old_base - v_new_base;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  UPDATE public.invoice SET total = total + d_total, total_base = total_base + d_base
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_apply_stock() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_apply_stock() FROM PUBLIC;

-- triggers/fn_invoice_recompute_amount_paid.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_recompute_amount_paid()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE i public.invoice%ROWTYPE; v_paid numeric;
BEGIN
  SELECT * INTO i FROM public.invoice WHERE id_business = NEW.id_business AND id = NEW.id_invoice FOR UPDATE;
  v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction
                       WHERE id_business = NEW.id_business AND id_invoice = NEW.id_invoice), 0);
  UPDATE public.invoice SET amount_paid = v_paid,
         amount_paid_base = public.fn_to_base(v_paid, i.exchange_rate)
   WHERE id_business = NEW.id_business AND id = NEW.id_invoice;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_recompute_amount_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_recompute_amount_paid() FROM PUBLIC;

-- triggers/fn_invoice_recompute_final_total.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_recompute_final_total()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; i public.invoice%ROWTYPE; dsc public.invoice_discount%ROWTYPE;
  v_final numeric;
BEGIN
  IF TG_TABLE_NAME = 'invoice' THEN v_biz := NEW.id_business; v_inv := NEW.id;
  ELSIF TG_OP = 'DELETE' THEN v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  SELECT * INTO i FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  SELECT * INTO dsc FROM public.invoice_discount WHERE id_business = v_biz AND id_invoice = v_inv;
  v_final := public.discount_applied(i.total, dsc.type, dsc.value);
  UPDATE public.invoice SET final_total = v_final,
         final_total_base = public.fn_to_base(v_final, i.exchange_rate)
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_recompute_final_total() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_recompute_final_total() FROM PUBLIC;

-- triggers/fn_invoice_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv_cur bigint; v_left numeric; v_inv_rate numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'invoice_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  SELECT i.id_currency, i.final_total - i.amount_paid INTO v_inv_cur, v_left
    FROM public.invoice i
   WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
     FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
  END IF;
  IF NEW.id_currency = v_inv_cur THEN
    NEW.amount_in_invoice_currency := NEW.amount;
  ELSE
    v_inv_rate := public.fn_current_rate(NEW.id_business, v_inv_cur);
    NEW.amount_in_invoice_currency := public.fn_from_base(NEW.amount_in_base_currency, v_inv_rate);
    -- CENT STEP RULE (0242): a payment that one cent less would not cover settles exactly what is left
    IF NEW.type = 'payment' AND NEW.amount_in_invoice_currency > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate), v_inv_rate) < v_left THEN
      NEW.amount_in_invoice_currency := v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_invoice_transaction_overpay.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_transaction_overpay()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  o public.invoice_transaction%ROWTYPE; v_type public.invoice_transaction_type; v_inv bigint; v_amt numeric;
  v_final numeric; v_paid numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_inv := o.id_invoice; v_amt := -o.amount_in_invoice_currency;
  ELSE
    v_type := NEW.type; v_inv := NEW.id_invoice; v_amt := NEW.amount_in_invoice_currency;
  END IF;
  IF v_amt = 0 THEN RETURN NEW; END IF;
  SELECT final_total INTO v_final FROM public.invoice WHERE id_business = NEW.id_business AND id = v_inv FOR UPDATE;
  v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction
                       WHERE id_business = NEW.id_business AND id_invoice = v_inv), 0);
  IF v_amt > 0 THEN
    IF v_type = 'payment' AND NEW.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_invoice = v_inv) THEN
      RETURN NEW;   -- PAYING A SUPPLIER IN ADVANCE
    END IF;
    IF v_amt > v_final - v_paid THEN
      PERFORM public.fn_raise('OVERPAY',
        pg_catalog.format('overpay: invoice final_total=%s, paid=%s, attempted=%s', v_final, v_paid, v_amt), 'invoice', v_inv);
    END IF;
  ELSIF v_paid + v_amt < 0 THEN
    PERFORM public.fn_raise('REFUND_TOO_BIG', pg_catalog.format('invoice %s: paid would be %s, below zero', v_inv, v_paid + v_amt), 'invoice', v_inv);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_overpay() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_overpay() FROM PUBLIC;

-- triggers/fn_product_finish_set_cost_base.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_set_cost_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rate numeric; v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  -- NUMBER LIMIT RULE (0144): the total and the cost of one are checked before they are saved, so a huge total over a tiny
  -- quantity is refused with its own code, never "numeric field overflow"; each is a number with 3 digits after the point
  -- (MONEY IS A NUMBER RULE, 0242)
  IF NEW.total_cost IS NULL THEN PERFORM public.fn_check_amount(pg_catalog.round(NEW.quantity * NEW.cost, 3), 'product_finish', NEW.id); END IF;
  NEW.total_cost := COALESCE(NEW.total_cost, pg_catalog.round(NEW.quantity * NEW.cost, 3));
  PERFORM public.fn_check_amount(NEW.total_cost, 'product_finish', NEW.id);
  PERFORM public.fn_check_amount(pg_catalog.round(NEW.total_cost / NEW.quantity, 3), 'product_finish', NEW.id);
  NEW.cost := pg_catalog.round(NEW.total_cost / NEW.quantity, 3);
  IF NEW.source = 'purchase' THEN
    SELECT i.exchange_rate INTO v_rate
      FROM public.invoice i
     WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
    END IF;
    -- MONEY MATH RULE: one rounding, from the exact total (not from the rounded cost of one)
    v_base := pg_catalog.round(NEW.total_cost * v_rate / NEW.quantity, 3);
    PERFORM public.fn_check_amount(v_base, 'product_finish', NEW.id);
    NEW.cost_base := v_base;
  ELSE
    NEW.cost_base := NEW.cost;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_set_cost_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_set_cost_base() FROM PUBLIC;

-- triggers/fn_reservation_apply_line.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_apply_line()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sign integer; v_sell numeric; v_cost numeric; v_dcost numeric; r public.reservation%ROWTYPE;
  dsc public.reservation_discount%ROWTYPE; v_total numeric; v_final numeric;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  IF TG_OP = 'UPDATE' AND NOT (OLD.is_deleted = false AND NEW.is_deleted = true) THEN
    -- correct_batch changed price_buy: only the profit moves (the customer pays price_sell)
    v_dcost := pg_catalog.round(NEW.quantity * NEW.price_buy, 3) - pg_catalog.round(OLD.quantity * OLD.price_buy, 3);
    UPDATE public.reservation SET profit = profit - v_dcost, final_profit = final_profit - v_dcost, updated_at = pg_catalog.now()
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
    RETURN NULL;
  END IF;
  v_sign := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  v_sell := pg_catalog.round(NEW.quantity * NEW.price_sell, 3);
  v_cost := pg_catalog.round(NEW.quantity * NEW.price_buy, 3);
  SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation;
  v_total := r.total + v_sign * v_sell;
  v_final := public.discount_applied(v_total, dsc.type, dsc.value);
  UPDATE public.reservation
     SET total = v_total,
         profit = r.profit + v_sign * (v_sell - v_cost),
         final_total = v_final,
         final_profit = v_final - ((r.total - r.profit) + v_sign * v_cost),
         updated_at = pg_catalog.now()
   WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_apply_line() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_apply_line() FROM PUBLIC;

-- triggers/fn_reservation_recompute_discount.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_recompute_discount()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint := COALESCE(NEW.id_business, OLD.id_business);
  v_res bigint := COALESCE(NEW.id_reservation, OLD.id_reservation);
  r public.reservation%ROWTYPE; dsc public.reservation_discount%ROWTYPE; v_final numeric;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = v_biz AND id = v_res FOR UPDATE;
  SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = v_biz AND id_reservation = v_res;
  v_final := public.discount_applied(r.total, dsc.type, dsc.value);
  UPDATE public.reservation SET final_total = v_final, final_profit = v_final - (r.total - r.profit), updated_at = pg_catalog.now()
   WHERE id_business = v_biz AND id = v_res;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_recompute_discount() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_recompute_discount() FROM PUBLIC;

-- triggers/fn_reservation_set_is_paid.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_set_is_paid()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_unpaid numeric := COALESCE(NEW.final_total, 0) - COALESCE(NEW.paid, 0);
BEGIN
  NEW.is_paid := v_unpaid <= 0;
  IF NEW.is_discharged AND (TG_OP = 'INSERT' OR NOT OLD.is_discharged) AND v_unpaid <> 0 THEN
    PERFORM public.fn_raise('BILL_UNPAID',
      pg_catalog.format('bill %s.%s cannot close: total %s, settled %s', NEW.id_business, NEW.id, NEW.final_total, NEW.paid),
      'reservation', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_set_is_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_set_is_paid() FROM PUBLIC;

-- triggers/fn_reservation_transaction_change_cash.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_change_cash()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.reservation_transaction%ROWTYPE; v_cbase numeric;
BEGIN
  SELECT * INTO p FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_payment_transaction;
  IF NOT FOUND OR p.type <> 'payment' OR p.payment_method <> 'cash' THEN
    PERFORM public.fn_raise('CHANGE_NEEDS_CASH', pg_catalog.format('change %s is given back only for a cash payment', NEW.id_payment_transaction),
      'reservation_transaction', NEW.id_payment_transaction);
  END IF;
  -- this fires before trg_reservation_transaction_fill_base, so the change's base value is worked out here: a change row
  -- copied by correct_transaction keeps the value saved on the row it copies (as fill_base does), a new one takes the
  -- owner's rate now; the payment is valued at the rate saved on it
  SELECT pg_catalog.abs(amount_in_base_currency) INTO v_cbase FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction AND id_currency = NEW.id_currency AND amount = NEW.amount;
  IF v_cbase IS NULL THEN
    v_cbase := public.fn_to_base(pg_catalog.abs(NEW.amount), public.fn_current_rate(NEW.id_business, NEW.id_currency));
  END IF;
  IF v_cbase >= public.fn_to_base(p.amount, p.exchange_rate) THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('change for payment %s must be worth less than the money handed over', p.id),
      'reservation_transaction', p.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_change_cash() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_change_cash() FROM PUBLIC;

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  IF NEW.id_corrected_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
    IF FOUND AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount THEN
      NEW.exchange_rate := o.exchange_rate;
      NEW.amount_in_base_currency := o.amount_in_base_currency;
      RETURN NEW;
    END IF;
  END IF;
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    SELECT final_total - paid + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0) INTO v_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      NEW.amount_in_base_currency := v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer);
    IF NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_reservation_transaction_overpay_debt.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_overpay_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE; v_type public.reservation_transaction_type; v_res bigint; v_cust bigint;
        v_amt numeric; v_owed numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_res := o.id_reservation; v_cust := o.id_business_customer; v_amt := -o.amount_in_base_currency;
  ELSE
    v_type := NEW.type; v_res := NEW.id_reservation; v_cust := NEW.id_business_customer; v_amt := NEW.amount_in_base_currency;
  END IF;
  -- PAID DEBT STAYS (0140): a debt that goes down must still cover what this customer paid or was forgiven on this bill.
  -- Example: Omar's dinner was put on Ahmed's tab by mistake and Ahmed paid 1,000 of it; moving it to Omar first would
  -- leave Ahmed's 1,000 on a bill he no longer owes. Staff cancel that payment first, then move the debt.
  IF v_type = 'debt' AND v_amt < 0 THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
    IF v_owed + v_amt < 0 THEN
      PERFORM public.fn_raise('DEBT_ALREADY_PAID',
        pg_catalog.format('bill %s: customer %s already paid part of this debt (still owed on it: %s); cancel that payment first',
          v_res, v_cust, v_owed), 'business_customer', v_cust);
    END IF;
    RETURN NEW;
  END IF;
  IF v_type NOT IN ('debt_payment', 'debt_write_off') OR v_amt <= 0 THEN
    RETURN NEW;
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
  PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
  v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
  IF v_amt > v_owed THEN
    PERFORM public.fn_raise('DEBT_OVERPAY', pg_catalog.format('debt overpay: bill %s owes %s, attempted %s', v_res, v_owed, v_amt),
      'business_customer', v_cust);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_overpay_debt() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_overpay_debt() FROM PUBLIC;

-- triggers/fn_supplier_summary_recompute.sql
CREATE OR REPLACE FUNCTION public.fn_supplier_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_due numeric; v_due_base numeric;
BEGIN
  PERFORM 1 FROM public.business_supplier_summary
   WHERE id_business = NEW.id_business AND id_supplier = NEW.id_supplier AND id_currency = NEW.id_currency FOR UPDATE;
  SELECT COALESCE(SUM(final_total - amount_paid), 0), COALESCE(SUM(final_total_base - amount_paid_base), 0)
    INTO v_due, v_due_base
    FROM public.invoice WHERE id_business = NEW.id_business AND id_supplier = NEW.id_supplier AND id_currency = NEW.id_currency;
  UPDATE public.business_supplier_summary SET total_due = v_due, total_due_base = v_due_base
   WHERE id_business = NEW.id_business AND id_supplier = NEW.id_supplier AND id_currency = NEW.id_currency;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_supplier_summary_recompute() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_supplier_summary_recompute() FROM PUBLIC;

-- triggers/fn_currency_lock_fields.sql
CREATE OR REPLACE FUNCTION public.fn_currency_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.invoice WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.exchange_rate WHERE id_business = NEW.id_business
               AND NEW.id IN (id_currency_from, id_currency_to)) THEN
    PERFORM public.fn_raise('CURRENCY_LOCKED',
      pg_catalog.format('currency %s.%s: the code cannot change once it is used', NEW.id_business, OLD.code),
      'currency', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_currency_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_lock_fields() FROM PUBLIC;
CREATE TRIGGER trg_currency_lock_fields BEFORE UPDATE ON public.currency
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND OLD.code IS DISTINCT FROM NEW.code
 ) EXECUTE FUNCTION public.fn_currency_lock_fields();
