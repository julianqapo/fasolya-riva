-- 0424_overpayment_on_reservation
--
-- RUNS ON: both
-- WHAT:    Supports type = 'overpayment' on reservation_transaction (enum added in 0423):
--          - reservation_transaction_amount_sign_check allows 'overpayment' with amount <> 0 (+ received, - returned).
--          - fn_business_summary_recompute, fn_reconcile_truth and make_monthly_snapshots include cash 'overpayment'
--            rows in business_summary.balance.
--          - fn_reservation_transaction_fill_base snaps foreign-currency overpayment returns via app.refund_base.
--          - trg_reservation_transaction_refund_cap ensures SUM(overpayment) on a bill never goes below 0.
--          - correct_transaction refuses editing 'overpayment' rows; cancel_transaction refuses cancelling positive
--            overpayments and requires 'corrections' permission to cancel an overpayment return.
--          - Adds list_overpaid_bills() and refund_overpayment(...) RPCs on both cloud and local servers.
-- WHY:     Every payment and refund tied to a reservation now lives on reservation_transaction (never add_take_money),
--          leaving reservation.paid, closed-bill balance checks and sales reports untouched, and letting hybrid shop PCs
--          refund overpayments 100% locally even offline with zero cloud timeout race.
-- SAFE:    Widens one CHECK (NOT VALID), replaces trigger/RPC functions with unchanged signatures, and adds two new RPCs.
-- MATCHES: sql/tables/reservation_transaction.sql; sql/triggers/fn_business_summary_recompute.sql;
--          sql/triggers/fn_reservation_transaction_fill_base.sql; sql/triggers/fn_reservation_transaction_refund_cap.sql;
--          sql/rpc/fn_reconcile_truth.sql; sql/rpc/make_monthly_snapshots.sql; sql/rpc/correct_transaction.sql;
--          sql/rpc/cancel_transaction.sql; sql/rpc/list_overpaid_bills.sql; sql/rpc/refund_overpayment.sql

-- tables/reservation_transaction.sql
ALTER TABLE public.reservation_transaction DROP CONSTRAINT reservation_transaction_amount_sign_check;
ALTER TABLE public.reservation_transaction ADD CONSTRAINT reservation_transaction_amount_sign_check CHECK (
  id_reversed_transaction IS NOT NULL
  OR (type = 'refund' AND amount < 0)
  OR (type = 'debt_payment' AND is_change AND amount < 0)
  OR (type IN ('debt', 'write_off', 'debt_write_off', 'overpayment') AND amount <> 0)
  OR (type NOT IN ('refund', 'debt', 'write_off', 'debt_write_off', 'overpayment') AND NOT is_change AND amount > 0)) NOT VALID;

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
    IF NEW.type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND NEW.payment_method = 'cash' THEN d_balance := NEW.amount; END IF;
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

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_left numeric; v_owed numeric; o public.reservation_transaction%ROWTYPE; v_rate numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  PERFORM public.fn_check_amount(NEW.amount, 'reservation_transaction', NULL);   -- NUMBER LIMIT RULE (0144), before any arithmetic on it
  -- WRONG RATE CORRECTION RULE (0274): correct_transaction asked for today's rate (app.correction_todays_rate), for a row saved
  -- while the owner's rate was mistyped: the copy and its change take today's rate like a new row
  IF NEW.id_corrected_transaction IS NOT NULL AND COALESCE(pg_catalog.current_setting('app.correction_todays_rate', true), '') <> 'on' THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
    IF FOUND AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount THEN
      NEW.exchange_rate := o.exchange_rate;
      NEW.amount_in_base_currency := o.amount_in_base_currency;
      RETURN NEW;
    END IF;
    IF FOUND AND o.id_currency = NEW.id_currency THEN v_rate := o.exchange_rate; END IF;
  END IF;
  -- CORRECTION RATE RULE (0271): a corrected amount in the same currency keeps the row's own rate, the one the money was
  -- handed over at; only a change of currency takes today's. Example: $11.46 paid a 15,000 bill at 1,310; the dollar is now
  -- 1,320; fixed to $11.45, today's rate made it 15,114 and refunded 114 when the guest was really 0.5 short.
  NEW.exchange_rate := COALESCE(v_rate, public.fn_current_rate(NEW.id_business, NEW.id_currency));
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate);
  IF NEW.amount <> 0 AND NEW.amount_in_base_currency = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this amount is too small to convert to the base currency', 'reservation_transaction', NULL);
  END IF;
  IF NEW.type = 'payment' THEN
    -- the cap aims at what is left plus the change given back with this payment in another currency, which fn_take_payment
    -- sets for this one row (app.payment_change_base, 0229). Why: aimed at what is left alone, a whole-dollar payment was cut
    -- to the bill and the change then left it short. Example: $50 (65,500) for 65,000 with 500 IQD change closed at 64,500.
    -- 0417: never in the base currency (rate = 1), never when nothing is left (v_left <= 0), never when amount < 0.01.
    SELECT final_total - paid + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0) INTO v_left
      FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND NEW.amount >= 0.01
       AND NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_left THEN
      NEW.amount_in_base_currency := v_left;
    END IF;
  ELSIF NEW.type IN ('refund', 'debt_payment') AND NEW.is_change AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.change_base', true), '') <> '' THEN
    -- CHANGE CURRENCY RULE (0277, debt payments 0278): all the extra back in another currency counts exactly what the bill
    -- or the debt got above what was left (app.change_base, set by fn_take_payment or record_debt_payment for this one row)
    -- when within one cent of it. Example: 20,000 IQD on a 15,000 bill, $3.82 back at 1,310 (5,004.2) counts 5,000, so the
    -- bill is paid exactly 15,000. Before the debt payment branch, which a debt payment's change row would enter first.
    v_left := NULLIF(pg_catalog.current_setting('app.change_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    -- the cap aims at what is owed plus the change given back with this debt payment in another currency (0258)
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer)
      + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
    IF NEW.exchange_rate <> 1 AND v_owed > 0 AND NEW.amount >= 0.01
       AND NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 0.01, NEW.exchange_rate) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  ELSIF ((NEW.type = 'refund' AND NOT NEW.is_change) OR (NEW.type = 'overpayment' AND NEW.amount < 0))
        AND NEW.id_corrected_transaction IS NULL
        AND COALESCE(pg_catalog.current_setting('app.refund_base', true), '') <> '' THEN
    -- REFUND CURRENCY RULE (0276, 0424): money handed back in another currency counts exactly what goes back (app.refund_base,
    -- set by fn_refund_money or refund_overpayment for this one row) when it is within one cent of it. Example: 5,000 IQD back
    -- as $3.82 at 1,310 (5,004.2) counts 5,000, so the bill (or its overpayment balance) ends exact.
    v_left := NULLIF(pg_catalog.current_setting('app.refund_base', true), '')::numeric;
    IF NEW.exchange_rate <> 1 AND v_left > 0 AND -NEW.amount >= 0.01
       AND public.fn_to_base(-NEW.amount - 0.01, NEW.exchange_rate) < v_left
       AND public.fn_to_base(-NEW.amount + 0.01, NEW.exchange_rate) > v_left THEN
      NEW.amount_in_base_currency := -v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;

-- triggers/fn_reservation_transaction_refund_cap.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_refund_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_in numeric; v_in_no_change numeric;
BEGIN
  IF NEW.type = 'overpayment' THEN
    SELECT COALESCE(SUM(amount_in_base_currency), 0) INTO v_in
      FROM public.reservation_transaction
     WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
       AND type = 'overpayment';
    IF v_in < 0 THEN
      PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: overpayment returned would leave %s (below 0)',
        NEW.id_reservation, v_in), 'reservation', NEW.id_reservation);
    END IF;
    RETURN NULL;
  END IF;
  SELECT COALESCE(SUM(amount_in_base_currency), 0),
         COALESCE(SUM(amount_in_base_currency) FILTER (WHERE NOT is_change), 0)
    INTO v_in, v_in_no_change
    FROM public.reservation_transaction
   WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
     AND type IN ('payment', 'refund', 'debt_payment');
  IF v_in < 0 THEN
    -- WRONG RATE CORRECTION RULE (0274): a payment saved at a mistyped rate whose change was already handed out may end
    -- below 0 when revalued at today's rate (correct_transaction writes off the gap). Checked from the rows themselves so
    -- no caller can bypass the cap by setting app.correction_todays_rate: non-change money in is still >= 0, and this row
    -- is either the revalued change copy or the reversal of the same-currency payment that was revalued with change.
    -- Example: $2 cash at 13,100 gave 11,200 IQD back; at 1,310 only 2,620 came in, and 8,580 of cash given out is written off.
    IF v_in_no_change >= 0 AND (
      (NEW.is_change AND NEW.id_corrected_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction n
          JOIN public.reservation_transaction o ON o.id_business = n.id_business AND o.id = n.id_corrected_transaction
          JOIN public.reservation_transaction co ON co.id_business = NEW.id_business AND co.id = NEW.id_corrected_transaction
         WHERE n.id_business = NEW.id_business AND n.id = NEW.id_payment_transaction
           AND n.id_currency = o.id_currency
           AND (n.exchange_rate <> o.exchange_rate OR NEW.exchange_rate <> co.exchange_rate)))
      OR (NEW.id_reversed_transaction IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.reservation_transaction n
         WHERE n.id_business = NEW.id_business AND n.id_corrected_transaction = NEW.id_reversed_transaction
           AND n.id_currency = NEW.id_currency
           AND EXISTS (SELECT 1 FROM public.reservation_transaction c
                         JOIN public.reservation_transaction co ON co.id_business = c.id_business AND co.id = c.id_corrected_transaction
                        WHERE c.id_business = n.id_business AND c.id_payment_transaction = n.id
                          AND c.is_change AND c.id_corrected_transaction IS NOT NULL
                          AND (n.exchange_rate <> NEW.exchange_rate OR c.exchange_rate <> co.exchange_rate))))
    ) THEN
      RETURN NULL;
    END IF;
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: net money on this bill would be %s (below 0)',
      NEW.id_reservation, v_in), 'reservation', NEW.id_reservation);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_refund_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_refund_cap() FROM PUBLIC;

DROP TRIGGER trg_reservation_transaction_refund_cap ON public.reservation_transaction;
CREATE CONSTRAINT TRIGGER trg_reservation_transaction_refund_cap AFTER INSERT ON public.reservation_transaction
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.type IN ('payment', 'refund', 'debt_payment', 'overpayment') AND NEW.amount_in_base_currency < 0)
  EXECUTE FUNCTION public.fn_reservation_transaction_refund_cap();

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
                             AND type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND payment_method = 'cash'), 0)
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

-- rpc/make_monthly_snapshots.sql
CREATE OR REPLACE FUNCTION public.make_monthly_snapshots(p_id_business bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE b public.business%ROWTYPE; v_month date; v_end timestamptz; c record; v_base bigint; v_n integer := 0;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO b FROM public.business WHERE id = p_id_business;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  v_month := pg_catalog.date_trunc('month', b.created_at AT TIME ZONE b.timezone)::date;
  WHILE v_month < pg_catalog.date_trunc('month', pg_catalog.now() AT TIME ZONE b.timezone)::date LOOP
    v_end := ((v_month + interval '1 month')::timestamp AT TIME ZONE b.timezone);
    FOR c IN SELECT id FROM public.currency WHERE id_business = p_id_business LOOP
      IF NOT EXISTS (SELECT 1 FROM public.monthly_business_summary_snapshot WHERE id_business = p_id_business AND id_currency = c.id AND period_month = v_month) THEN
        INSERT INTO public.monthly_business_summary_snapshot (id_business, id_currency, balance, debt, customer_debt, tips, period_month)
        VALUES (p_id_business, c.id,
          COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = c.id AND created_at < v_end
                     AND type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND payment_method = 'cash'), 0)
          + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = c.id AND created_at < v_end), 0)
          - COALESCE((SELECT SUM(amount) FROM public.expenditure WHERE id_business = p_id_business AND id_currency = c.id AND payment_method = 'cash' AND created_at < v_end), 0)
          - COALESCE((SELECT SUM(amount) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_currency = c.id
                       AND type IN ('payment', 'refund') AND payment_method = 'cash' AND created_at < v_end), 0),
          COALESCE((SELECT SUM(i.final_total) FROM public.invoice i WHERE i.id_business = p_id_business AND i.id_currency = c.id AND i.created_at < v_end), 0)
          - COALESCE((SELECT SUM(t.amount_in_invoice_currency) FROM public.invoice_transaction t JOIN public.invoice i ON i.id_business = t.id_business
                       AND i.id = t.id_invoice WHERE t.id_business = p_id_business AND i.id_currency = c.id AND t.created_at < v_end), 0),
          CASE WHEN c.id = v_base THEN COALESCE((SELECT SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency ELSE -amount_in_base_currency END)
            FROM public.reservation_transaction WHERE id_business = p_id_business AND type IN ('debt', 'debt_payment', 'debt_write_off') AND created_at < v_end), 0) ELSE 0 END,
          COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = c.id AND type = 'tip' AND created_at < v_end), 0)
          + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = c.id AND is_tip_payout AND created_at < v_end), 0),
          v_month);
        v_n := v_n + 1;
      END IF;
    END LOOP;
    v_month := (v_month + interval '1 month')::date;
  END LOOP;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.make_monthly_snapshots(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.make_monthly_snapshots(bigint) FROM PUBLIC;

-- rpc/correct_transaction.sql
CREATE OR REPLACE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount numeric, p_settle_way text, p_note text,
  p_debts jsonb DEFAULT NULL, p_revalue boolean DEFAULT false, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; o public.reservation_transaction%ROWTYPE; r public.reservation%ROWTYPE;
  v_method public.payment_method; v_cust bigint; v_cur bigint; v_amt numeric; v_new bigint; v_gap numeric; v_base bigint;
  v_settled jsonb := '{}'::jsonb; v_moves boolean; p_id_reservation bigint;
  v_changes public.reservation_transaction[]; c public.reservation_transaction; v_cbase numeric;
  v_con text; v_before jsonb; sm record; v_settle text := p_settle_way; v_rate_moves boolean := false;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('corrections');
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
      't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way, 'ds', p_debts, 'tr', p_revalue, 'rc', p_refund_id_currency));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
    PERFORM public.fn_check_amount(p_amount, NULL, NULL);
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'reservation_transaction', p_id_transaction); END IF;
    p_id_reservation := o.id_reservation;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.is_change OR o.type IN ('write_off', 'debt_write_off', 'overpayment') OR o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'change rows, write-offs, overpayments and cancellations have nothing to correct', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    v_moves := o.type IN ('payment', 'refund', 'debt_payment', 'tip');
    v_method := CASE WHEN v_moves THEN COALESCE(p_payment_method, o.payment_method) END;
    v_cust := CASE WHEN o.type IN ('debt', 'debt_payment') THEN COALESCE(p_id_business_customer, o.id_business_customer) ELSE o.id_business_customer END;
    v_cur := CASE WHEN v_moves THEN COALESCE(p_id_currency, o.id_currency) ELSE o.id_currency END;
    v_amt := CASE WHEN v_moves AND p_amount IS NOT NULL THEN CASE WHEN o.type = 'refund' THEN -pg_catalog.abs(p_amount) ELSE pg_catalog.abs(p_amount) END ELSE o.amount END;
    -- WRONG RATE CORRECTION RULE (0274): today's rate counts as a change only where it differs from the row's own rate, or
    -- from the rate of a change row given back with it
    IF COALESCE(p_revalue, false) AND v_moves THEN
      v_rate_moves := o.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, o.id_currency)
        OR EXISTS (SELECT 1 FROM public.reservation_transaction c0 WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id
                     AND c0.is_change AND c0.exchange_rate IS DISTINCT FROM public.fn_current_rate(l.o_id_business, c0.id_currency));
    END IF;
    IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
       OR (COALESCE(p_revalue, false) AND NOT v_moves)
       OR (p_amount IS NOT NULL AND p_amount = 0)
       OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
           AND v_cur = o.id_currency AND v_amt = o.amount AND NOT v_rate_moves) THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
    END IF;
    IF v_cust IS DISTINCT FROM o.id_business_customer THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
    END IF;
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;
    -- a currency the owner turned off has its own answer (0260, CLEAR ERRORS): the row's own currency may be off since. Example:
    -- a $50 card payment, dollars turned off, then fixed to cash: "currency not found" sent the manager looking for dollars
    PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('CURRENCY_INACTIVE', 'this currency is turned off: turn it on again in Settings to correct this row', 'currency', v_cur);
    END IF;

    -- CORRECTION CHECKED AT THE END RULE (0270): the drawer and the tips are checked once, on the final result, never between
    -- taking the old row out and putting the new one in. Example: a 10,000 cash debt payment moved from Ahmed to Omar after
    -- the drawer was emptied: taking Ahmed's out made the drawer −10,000 for a moment, and the right fix was refused.
    SELECT COALESCE(pg_catalog.jsonb_object_agg(id_currency::text, pg_catalog.jsonb_build_array(balance, tips)), '{}'::jsonb)
      INTO v_before FROM public.business_summary WHERE id_business = l.o_id_business;
    PERFORM pg_catalog.set_config('app.money_check_at_end', 'on', true);
    PERFORM pg_catalog.set_config('app.correction_todays_rate', CASE WHEN COALESCE(p_revalue, false) THEN 'on' ELSE '' END, true);

    -- cancel the row and its change rows, then save the corrected copy and the change again with it. The change is
    -- cancelled before the copy is saved (0258): a debt payment's change adds back to what is owed, so the copy is
    -- checked against the debt as it stands with neither (DEBT_OVERPAY otherwise refused a correct copy).
    SELECT COALESCE(pg_catalog.array_agg(c0 ORDER BY c0.id), '{}') INTO v_changes FROM public.reservation_transaction c0
     WHERE c0.id_business = l.o_id_business AND c0.id_payment_transaction = o.id AND c0.is_change AND c0.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c0.id_business AND x.id_reversed_transaction = c0.id);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
    FOREACH c IN ARRAY v_changes LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_reversed_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, -c.amount, 0, c.id, p_note);
    END LOOP;
    -- the copy's rounding cap counts only the change rows that go back again with it (another currency, CHANGE GIVEN BACK
    -- RULE, 0415): a debt payment's since 0258, a bill payment's since 0275 (CORRECTION CHANGE CAP RULE). Each change at
    -- the rate its copy will take: its own, or today's when the correction counts again at today's rate (0274). Example:
    -- $20 (26,200) for a 15,000 bill with 11,195 back, saved as $200 and fixed to $20: the copy counted 26,200 and the bill
    -- 15,005; now 26,195. (0277) not revalued, each change copy keeps its own base (fill_base: same currency and amount),
    -- so its own base counts, also when it was counted exactly (CHANGE CURRENCY RULE)
    SELECT COALESCE(SUM(CASE WHEN COALESCE(p_revalue, false)
                             THEN public.fn_to_base(-x.amount, public.fn_current_rate(l.o_id_business, x.id_currency))
                             ELSE -x.amount_in_base_currency END), 0)
      INTO v_cbase FROM pg_catalog.unnest(v_changes) x WHERE x.id_currency <> v_cur;
    PERFORM pg_catalog.set_config('app.payment_change_base', CASE WHEN o.type IN ('payment', 'debt_payment') THEN v_cbase::text ELSE '' END, true);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
    RETURNING id INTO v_new;
    PERFORM pg_catalog.set_config('app.payment_change_base', '', true);
    -- the change again with the copy: a bill payment's as a 'refund', a debt payment's as a 'debt_payment' of the copy's customer.
    -- CHANGE GIVEN BACK RULE (0415): any change row in the copy's new currency stays cancelled (never re-inserted as same-currency change).
    FOREACH c IN ARRAY v_changes LOOP
      CONTINUE WHEN c.id_currency = v_cur;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
        id_payment_transaction, amount, amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
      VALUES (l.o_id_business, c.id_reservation, c.id_currency, 1, c.type, 'cash', true, v_new, c.amount, 0,
        CASE WHEN c.type = 'debt_payment' THEN v_cust END, c.id_staff, c.id, p_note);
    END LOOP;

    PERFORM pg_catalog.set_config('app.correction_todays_rate', '', true);

    SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
    IF r.is_discharged THEN
      v_gap := r.final_total - r.paid;
      -- WRONG RATE CORRECTION RULE (0274): only the database knows which way today's rate moved the row, so with no way
      -- given, short is written off and extra goes back the way the row was paid
      IF COALESCE(p_revalue, false) AND v_settle IS NULL THEN
        v_settle := CASE WHEN v_gap > 0 THEN 'write_off' WHEN v_gap < 0 THEN v_method::text END;
      END IF;
      SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
      IF v_gap > 0 AND v_settle = 'write_off' THEN
        -- ONE WRITE-OFF PERMISSION (0261): 'corrections', which this whole function already needs, covers the write-off too
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'write_off', v_gap, 0, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('write_off', v_gap);
      ELSIF v_gap > 0 AND v_settle = 'debt' THEN
        PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer AND is_active AND NOT is_deleted FOR UPDATE;
        IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', p_id_business_customer); END IF;
        INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
          id_business_customer, id_staff, note)
        VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt', v_gap, 0, p_id_business_customer, l.o_id_staff, p_note);
        v_settled := pg_catalog.jsonb_build_object('debt', v_gap);
      ELSIF v_gap < 0 THEN
        IF v_settle IS NULL OR v_settle NOT IN ('cash', 'card', 'transfer') THEN
          PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
        END IF;
        v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, v_settle::public.payment_method, p_note, p_debts, p_refund_id_currency);
      ELSIF v_gap > 0 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'the bill is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
      END IF;
    END IF;
    -- the same two rules as trg_business_summary_no_negative_balance and _no_negative_tips, on the final result: a drawer
    -- or tips may not end lower than they were and below 0 (0422)
    PERFORM pg_catalog.set_config('app.money_check_at_end', '', true);
    FOR sm IN SELECT id_currency, balance, tips FROM public.business_summary WHERE id_business = l.o_id_business LOOP
      IF sm.balance < 0 AND sm.balance < COALESCE((v_before -> sm.id_currency::text ->> 0)::numeric, 0) THEN
        PERFORM public.fn_raise('INSUFFICIENT_FUNDS',
          pg_catalog.format('insufficient funds in currency %s (business %s): the drawer would be %s', sm.id_currency, l.o_id_business, sm.balance),
          'business_summary', sm.id_currency);
      END IF;
      IF sm.tips < 0 AND sm.tips < COALESCE((v_before -> sm.id_currency::text ->> 1)::numeric, 0) THEN
        PERFORM public.fn_raise('TIPS_EXCEEDED',
          pg_catalog.format('tips handed out in currency %s (business %s) would be more than collected', sm.id_currency, l.o_id_business),
          'business_summary', sm.id_currency);
      END IF;
    END LOOP;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'update', pg_catalog.jsonb_build_object(
      'corrected_by', v_new, 'payment_method', v_method, 'id_business_customer', v_cust, 'id_currency', v_cur, 'amount', v_amt,
      'settled', v_settled, 'todays_rate', COALESCE(p_revalue, false), 'note', p_note), l.o_id_staff, NULL);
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
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, numeric, text, text, jsonb, boolean, bigint) TO authenticated;

-- rpc/cancel_transaction.sql
CREATE OR REPLACE FUNCTION public.cancel_transaction(p_id_transaction bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.reservation_transaction%ROWTYPE; v_ids jsonb := '[]'::jsonb; v_id bigint; ch record;
  v_con text; v_prev jsonb;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('cancel_payment');
    IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE)
      v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_transaction',
        pg_catalog.jsonb_build_object('t', p_id_transaction));
      IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    END IF;
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('payment %s not found', p_id_transaction), 'reservation_transaction', p_id_transaction);
    END IF;
    -- WRITE-OFF PERMISSION RULE (0268, 0424): only who may forgive may take a forgiving back; an online overpayment
    -- received (+) cannot be cancelled (return it via refund_overpayment), and undoing an overpayment return needs corrections.
    IF o.type = 'overpayment' AND o.amount > 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'an overpayment cannot be cancelled; return it with refund_overpayment', 'reservation_transaction', o.id);
    END IF;
    IF (o.type IN ('write_off', 'debt_write_off') OR o.type = 'overpayment') AND NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission corrections needed to cancel this row', 'reservation_transaction', o.id);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'reservation_transaction', o.id);
    END IF;
    IF o.is_change THEN
      PERFORM public.fn_raise('CHANGE_LINKED', 'change is cancelled only with its payment', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note)
    RETURNING id INTO v_id;
    v_ids := v_ids || pg_catalog.to_jsonb(v_id);
    FOR ch IN SELECT c.* FROM public.reservation_transaction c
               WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id AND c.is_change
                 AND c.id_reversed_transaction IS NULL
                 AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                                  WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id)
    LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_reversed_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note)
      RETURNING id INTO v_id;
      v_ids := v_ids || pg_catalog.to_jsonb(v_id);
    END LOOP;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'insert',
      pg_catalog.jsonb_build_object('cancelled', v_ids, 'note', p_note), l.o_id_staff, NULL);
    IF p_request_key IS NOT NULL THEN
      RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('cancelled', v_ids));
    END IF;
    RETURN pg_catalog.jsonb_build_object('cancelled', v_ids);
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
ALTER FUNCTION public.cancel_transaction(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_transaction(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_transaction(bigint, text, uuid) TO authenticated;

-- rpc/list_overpaid_bills.sql
CREATE FUNCTION public.list_overpaid_bills()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_base bigint; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
           'id_reservation', x.id_reservation, 'overpaid', x.overpaid, 'id_currency', v_base,
           'order_type', r.order_type, 'place_number', pl.number, 'paid_at', x.paid_at, 'note', x.note)
           ORDER BY x.paid_at DESC, x.id_reservation DESC), '[]'::jsonb)
    INTO v_out
    FROM (
      SELECT t.id_reservation,
             SUM(t.amount_in_base_currency) AS overpaid,
             MAX(t.created_at) FILTER (WHERE t.amount > 0) AS paid_at,
             (ARRAY_AGG(t.note ORDER BY t.id DESC) FILTER (WHERE t.amount > 0))[1] AS note
        FROM public.reservation_transaction t
       WHERE t.id_business = l.o_id_business AND t.type = 'overpayment'
       GROUP BY t.id_reservation
      HAVING SUM(t.amount_in_base_currency) > 0
    ) x
    JOIN public.reservation r ON r.id_business = l.o_id_business AND r.id = x.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_overpaid_bills() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_overpaid_bills() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_overpaid_bills() TO authenticated;

-- rpc/refund_overpayment.sql
CREATE FUNCTION public.refund_overpayment(p_request_key uuid, p_id_reservation bigint, p_amount numeric,
  p_refund_way public.payment_method, p_note text, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; v_overpaid numeric; v_cur bigint; v_base boolean; v_rate numeric; v_amt numeric; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_overpayment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'w', p_refund_way, 'c', p_refund_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  PERFORM public.fn_check_amount(p_amount, 'reservation', p_id_reservation);
  IF p_amount IS NULL OR p_amount <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'reservation', p_id_reservation);
  END IF;
  IF p_refund_way IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the money goes back', 'reservation', p_id_reservation);
  END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a refund needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  SELECT COALESCE(SUM(amount_in_base_currency), 0) INTO v_overpaid
    FROM public.reservation_transaction
   WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'overpayment';
  IF p_amount > v_overpaid THEN
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID',
      pg_catalog.format('bill %s: %s exceeds unreturned overpayment %s', p_id_reservation, p_amount, GREATEST(v_overpaid, 0)),
      'reservation', p_id_reservation);
  END IF;

  SELECT id, is_base INTO v_cur, v_base FROM public.currency
   WHERE id_business = l.o_id_business AND is_active AND (id = p_refund_id_currency OR (p_refund_id_currency IS NULL AND is_base));
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_refund_id_currency), 'currency', p_refund_id_currency);
  END IF;
  IF v_base THEN
    v_amt := p_amount;
  ELSE
    v_rate := public.fn_current_rate(l.o_id_business, v_cur);
    v_amt := GREATEST(pg_catalog.ceil(pg_catalog.round(p_amount / v_rate, 8) * 100) / 100, 0.01);
    WHILE public.fn_to_base(v_amt, v_rate) < p_amount LOOP v_amt := v_amt + 0.01; END LOOP;
    WHILE v_amt > 0.01 AND public.fn_to_base(v_amt, v_rate) > p_amount
          AND public.fn_to_base(v_amt - 0.01, v_rate) >= p_amount LOOP
      v_amt := v_amt - 0.01;
    END LOOP;
  END IF;

  PERFORM pg_catalog.set_config('app.refund_base', p_amount::text, true);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, v_cur, 1, 'overpayment', p_refund_way, -v_amt, 0, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM pg_catalog.set_config('app.refund_base', '', true);

  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_reservation', p_id_reservation, 'type', 'overpayment', 'amount', -v_amt, 'id_currency', v_cur,
    'payment_method', p_refund_way, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object(
    'id', v_id, 'refund_money', pg_catalog.jsonb_build_object('amount', v_amt, 'id_currency', v_cur)));
END
$$;
ALTER FUNCTION public.refund_overpayment(uuid, bigint, numeric, public.payment_method, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_overpayment(uuid, bigint, numeric, public.payment_method, text, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_overpayment(uuid, bigint, numeric, public.payment_method, text, bigint) TO authenticated;
