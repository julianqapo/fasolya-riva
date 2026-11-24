-- 0087_batch_saved_at_supplier_total
--
-- RUNS ON: both
-- WHAT:    BATCH TOTAL RULE. product_finish gets total_cost: what the supplier charged for the whole batch, as on the paper,
--          in the batch's currency. It is now the source of the batch's value: the invoice adds each batch at its
--          total_cost and takes a return off at its rounded share, ROUND(units × total_cost ÷ quantity); the cost of one
--          unit (cost, and cost_base in the base currency) is derived from it by trg_product_finish_set_cost_base, which
--          now also fires when the quantity, the total or a derived cost changes (a derived cost typed by hand is put
--          back). receive_stock and correct_batch take p_total_cost instead of p_cost (dropped and created again: an input
--          cannot be renamed in place). The field lock and the invoice's correction trigger also watch total_cost; the
--          nightly recount counts the same way. CHECK (total_cost >= 0) NOT VALID. Rows already saved get
--          total_cost = ROUND(quantity × cost), exactly what their invoice counted for them, on both servers the same way,
--          with the row triggers off for that one update (the read-only guard of a hybrid business's cloud copy would
--          refuse the cloud's own repair, and the local queue needs no row: both sides fill the same value, as in 0084).
--          A row pushed later by a shop still on an older version has no total_cost on the cloud: no cloud trigger or
--          recount reads a hybrid business's copy, and that shop's own update fills it (no shop runs yet).
-- WHY:     the cost of one unit is a whole number, so a supplier's total that does not divide by the quantity could not
--          be typed, and the invoice never matched the paper. Example: "3 cartons of cola, 10,000 IQD": 3,333 each made
--          the invoice 9,999, and paying the supplier the 10,000 on the paper was refused (OVERPAY); 3,334 each left
--          2 IQD owed for good. Now the batch is saved at 10,000, the invoice is 10,000 and the payment goes through;
--          each carton costs 3,333 in the profit of its sales.
-- MATCHES: sql/tables/product_finish.sql, sql/tables/invoice.sql; sql/triggers/fn_product_finish_set_cost_base.sql,
--          fn_product_finish_lock_fields.sql, fn_invoice_apply_stock.sql; sql/rpc/receive_stock.sql, correct_batch.sql,
--          delete_unused_batch.sql, fn_reconcile_truth.sql; sql/RULES.md BATCH TOTAL RULE, BATCH CORRECTION RULE,
--          MINIMUM INPUT RULE

ALTER TABLE public.product_finish ADD COLUMN total_cost bigint NULL;
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.product_finish SET total_cost = pg_catalog.round(quantity * cost)::bigint;
ALTER TABLE public.product_finish ENABLE TRIGGER USER;
-- SAFE CONSTRAINT RULE: NOT VALID; every row was just filled at 0 or more (cost >= 0, quantity > 0)
ALTER TABLE public.product_finish ADD CONSTRAINT product_finish_total_cost_check CHECK (total_cost >= 0) NOT VALID;

-- triggers/fn_product_finish_set_cost_base.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_set_cost_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rate numeric; v_inv_dec integer; v_base_dec integer;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  NEW.total_cost := COALESCE(NEW.total_cost, pg_catalog.round(NEW.quantity * NEW.cost)::bigint);
  NEW.cost := pg_catalog.round(NEW.total_cost / NEW.quantity)::bigint;
  IF NEW.source = 'purchase' THEN
    SELECT i.exchange_rate, ci.decimal_places, cb.decimal_places INTO v_rate, v_inv_dec, v_base_dec
      FROM public.invoice i
      JOIN public.currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
      JOIN public.currency cb ON cb.id_business = i.id_business AND cb.is_base
     WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
    END IF;
    -- MONEY MATH RULE: one rounding, from the exact total (not from the rounded cost of one)
    NEW.cost_base := pg_catalog.round(NEW.total_cost::numeric * v_rate
                       * pg_catalog.power(10::numeric, (v_base_dec - v_inv_dec)::numeric) / NEW.quantity)::bigint;
  ELSE
    NEW.cost_base := NEW.cost;
  END IF;
  RETURN NEW;
END
$$;
DROP TRIGGER trg_product_finish_set_cost_base_update ON public.product_finish;
CREATE TRIGGER trg_product_finish_set_cost_base_update BEFORE UPDATE OF total_cost, quantity, cost, cost_base ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND (OLD.total_cost IS DISTINCT FROM NEW.total_cost OR OLD.quantity IS DISTINCT FROM NEW.quantity
         OR OLD.cost IS DISTINCT FROM NEW.cost OR OLD.cost_base IS DISTINCT FROM NEW.cost_base))
  EXECUTE FUNCTION public.fn_product_finish_set_cost_base();

-- triggers/fn_product_finish_lock_fields.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_product IS DISTINCT FROM OLD.id_product OR NEW.source IS DISTINCT FROM OLD.source
     OR NEW.id_invoice IS DISTINCT FROM OLD.id_invoice
     OR COALESCE(pg_catalog.current_setting('app.correct_batch', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BATCH_LOCKED',
      pg_catalog.format('batch %s.%s: product, source and invoice cannot change; quantity and total only through correct_batch', NEW.id_business, NEW.id),
      'product_finish', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
DROP TRIGGER trg_product_finish_lock_fields ON public.product_finish;
CREATE TRIGGER trg_product_finish_lock_fields BEFORE UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_product IS DISTINCT FROM NEW.id_product OR OLD.source IS DISTINCT FROM NEW.source
                     OR OLD.id_invoice IS DISTINCT FROM NEW.id_invoice OR OLD.quantity IS DISTINCT FROM NEW.quantity
                     OR OLD.cost IS DISTINCT FROM NEW.cost OR OLD.cost_base IS DISTINCT FROM NEW.cost_base
                     OR OLD.total_cost IS DISTINCT FROM NEW.total_cost)
 ) EXECUTE FUNCTION public.fn_product_finish_lock_fields();

-- triggers/fn_invoice_apply_stock.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_apply_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; d_total bigint := 0; d_base bigint := 0;
  b public.product_finish%ROWTYPE; m record;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN                      -- B: a return
    SELECT * INTO b FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
    IF b.id_invoice IS NULL THEN RETURN NULL; END IF;
    d_total := -pg_catalog.round(NEW.quantity * b.total_cost / b.quantity)::bigint;
    d_base  := -pg_catalog.round(NEW.quantity * b.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := b.id_invoice;
  ELSIF TG_OP = 'INSERT' THEN                                             -- A: batch saved
    d_total := NEW.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  ELSIF TG_OP = 'DELETE' THEN                                             -- A: batch deleted
    d_total := -OLD.total_cost;
    d_base  := -pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE                                                                    -- C: corrected batch
    d_total := NEW.total_cost - OLD.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint - pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    FOR m IN SELECT quantity FROM public.product_finish_movement
              WHERE id_business = NEW.id_business AND id_product_finish = NEW.id AND type = 'returned_to_supplier' LOOP
      d_total := d_total + pg_catalog.round(m.quantity * OLD.total_cost / OLD.quantity)::bigint
                         - pg_catalog.round(m.quantity * NEW.total_cost / NEW.quantity)::bigint;
      d_base  := d_base + pg_catalog.round(m.quantity * OLD.cost_base)::bigint - pg_catalog.round(m.quantity * NEW.cost_base)::bigint;
    END LOOP;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  UPDATE public.invoice SET total = total + d_total, total_base = total_base + d_base
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
DROP TRIGGER trg_product_finish_invoice_update ON public.product_finish;
CREATE TRIGGER trg_product_finish_invoice_update AFTER UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.id_invoice IS NOT NULL AND (OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.total_cost IS DISTINCT FROM NEW.total_cost
                                 OR OLD.cost_base IS DISTINCT FROM NEW.cost_base))
 ) EXECUTE FUNCTION public.fn_invoice_apply_stock();

-- rpc/fn_reconcile_truth.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_truth(p_id_business bigint, p_kind text, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v jsonb; v_tot bigint; v_cost bigint; dsc public.reservation_discount%ROWTYPE; idsc public.invoice_discount%ROWTYPE;
  i public.invoice%ROWTYPE; v_fin bigint; v_paid bigint; v_idec integer; v_bdec integer; v_base bigint; v_cur bigint;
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
    SELECT COALESCE(SUM(pg_catalog.round(quantity * price_sell)), 0)::bigint, COALESCE(SUM(pg_catalog.round(quantity * price_buy)), 0)::bigint
      INTO v_tot, v_cost FROM public.reservation_order WHERE id_business = p_id_business AND id_reservation = p_id AND NOT is_deleted;
    SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = p_id_business AND id_reservation = p_id;
    v_fin := public.discount_applied(v_tot, dsc.type, dsc.value);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'profit', v_tot - v_cost, 'final_total', v_fin, 'final_profit', v_fin - v_cost,
      'paid', COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                         AND id_reservation = p_id AND type IN ('payment', 'refund', 'write_off', 'debt')), 0));
  ELSIF p_kind = 'invoice' THEN
    SELECT * INTO i FROM public.invoice WHERE id_business = p_id_business AND id = p_id;
    SELECT * INTO idsc FROM public.invoice_discount WHERE id_business = p_id_business AND id_invoice = p_id;
    SELECT ci.decimal_places, cb.decimal_places INTO v_idec, v_bdec FROM public.currency ci
      JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base WHERE ci.id_business = p_id_business AND ci.id = i.id_currency;
    -- BATCH TOTAL RULE: each batch at its total_cost, each return at its rounded share of it
    SELECT COALESCE(SUM(pf.total_cost), 0)::bigint - COALESCE(SUM(r.ret), 0)::bigint,
           COALESCE(SUM(pg_catalog.round(pf.quantity * pf.cost_base)), 0)::bigint - COALESCE(SUM(r.ret_base), 0)::bigint
      INTO v_tot, v_cost
      FROM public.product_finish pf
      LEFT JOIN LATERAL (SELECT SUM(pg_catalog.round(m.quantity * pf.total_cost / pf.quantity)) ret, SUM(pg_catalog.round(m.quantity * pf.cost_base)) ret_base
                           FROM public.product_finish_movement m WHERE m.id_business = pf.id_business AND m.id_product_finish = pf.id
                            AND m.type = 'returned_to_supplier') r ON true
     WHERE pf.id_business = p_id_business AND pf.id_invoice = p_id;
    v_fin := public.discount_applied(v_tot, idsc.type, idsc.value);
    v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_invoice = p_id), 0);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'total_base', v_cost, 'final_total', v_fin,
      'final_total_base', public.fn_to_base(v_fin, i.exchange_rate, v_idec, v_bdec), 'amount_paid', v_paid,
      'amount_paid_base', public.fn_to_base(v_paid, i.exchange_rate, v_idec, v_bdec));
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

-- rpc/delete_unused_batch.sql
CREATE OR REPLACE FUNCTION public.delete_unused_batch(p_id_product_finish bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  DELETE FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'delete', pg_catalog.jsonb_build_object(
    'id_product', b.id_product, 'quantity', b.quantity, 'total_cost', b.total_cost, 'cost', b.cost, 'id_invoice', b.id_invoice), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('deleted', true);
END
$$;

-- rpc/receive_stock.sql
DROP FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date);
CREATE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost bigint, p_source public.batch_source,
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
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR SHARE;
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
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, bigint, public.batch_source, bigint, date) TO authenticated;

-- rpc/correct_batch.sql
DROP FUNCTION public.correct_batch(bigint, numeric, bigint, text);
CREATE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_moved numeric; v_paid bigint; v_final bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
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
ALTER FUNCTION public.correct_batch(bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) TO authenticated;
