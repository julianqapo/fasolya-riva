-- 0008_triggers
--
-- RUNS ON: both
-- WHAT:    Creates every trigger function that runs on both servers, and attaches each to its table:
--          the append-only guards, the business lock on every synced table, the sign-up rows, the
--          owner-row and currency rules, stock and batch caches, invoice totals and payments, bill
--          totals, the paid flag and the closed-bill balance check, cancelling a line, money rows
--          (rate, base amount, reversal, overpay), debts, the drawer, order steps. Also the helper
--          fn_business_has_records.
-- WHY:     These keep every cached total right whichever function writes, and refuse what must never
--          happen even if a function has a bug (ATOMICITY: GUARD or COMPUTE). The SYNC LOCK GUARD and
--          the two cloud-only triggers come in their own migrations.
-- MATCHES: sql/rpc/fn_business_has_records.sql and sql/triggers/<name>.sql for each function below.

-- rpc/fn_business_has_records.sql
CREATE FUNCTION public.fn_business_has_records(p_id_business bigint)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  t text;
  v_found boolean;
BEGIN
  IF (SELECT pg_catalog.count(*) FROM public.staff WHERE id_business = p_id_business) > 1
     OR (SELECT pg_catalog.count(*) FROM public.currency WHERE id_business = p_id_business) > 1
     OR (SELECT pg_catalog.count(*) FROM public.business_summary WHERE id_business = p_id_business) > 1 THEN
    RETURN true;
  END IF;
  FOR t IN
    SELECT c.table_name::text FROM information_schema.columns c
      JOIN information_schema.tables tb ON tb.table_schema = c.table_schema AND tb.table_name = c.table_name
     WHERE c.table_schema = 'public' AND c.column_name = 'id_business' AND tb.table_type = 'BASE TABLE'
       AND c.table_name NOT IN ('staff', 'currency', 'business_summary', 'business_invoice_counter',
                                'business_sync', 'daily_job_run', 'system_error_log', 'request_key', 'sync_queue')
  LOOP
    EXECUTE pg_catalog.format('SELECT EXISTS (SELECT 1 FROM public.%I WHERE id_business = $1)', t)
      INTO v_found USING p_id_business;
    IF v_found THEN
      RETURN true;
    END IF;
  END LOOP;
  RETURN false;
END
$$;

ALTER FUNCTION public.fn_business_has_records(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_has_records(bigint) FROM PUBLIC;

-- triggers/fn_raise_immutable.sql
CREATE FUNCTION public.fn_raise_immutable()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('APPEND_ONLY',
    pg_catalog.format('%s is append-only: %s is not allowed. Insert a reversal row instead.', TG_TABLE_NAME, TG_OP),
    TG_TABLE_NAME, NULL);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_raise_immutable() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_raise_immutable() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['reservation_transaction','invoice_transaction','product_finish_movement',
    'add_take_money','expenditure','log','product_price_history','exchange_rate_history','order_status'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_immutable BEFORE UPDATE OR DELETE ON public.%1$I
      FOR EACH ROW EXECUTE FUNCTION public.fn_raise_immutable()', t);
  END LOOP;
END $$;

-- triggers/fn_block_on_lockdown.sql
CREATE FUNCTION public.fn_block_on_lockdown()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_block_on_lockdown(CASE WHEN TG_OP = 'DELETE' THEN OLD.id_business ELSE NEW.id_business END);
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END
$$;
ALTER FUNCTION public.fn_block_on_lockdown() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_block_on_lockdown() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_block_on_lockdown BEFORE INSERT OR UPDATE OR DELETE ON public.%1$I
      FOR EACH ROW EXECUTE FUNCTION public.fn_block_on_lockdown()', t);
  END LOOP;
END $$;

-- triggers/fn_add_take_money_fill_base.sql
CREATE FUNCTION public.fn_add_take_money_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_pay_dec integer; v_base_dec integer;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  SELECT ci.decimal_places, cb.decimal_places INTO v_pay_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_add_take_money_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_add_take_money_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_add_take_money_fill_base BEFORE INSERT ON public.add_take_money
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NULL) EXECUTE FUNCTION public.fn_add_take_money_fill_base();

-- triggers/fn_add_take_money_reverse.sql
CREATE FUNCTION public.fn_add_take_money_reverse()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE o public.add_take_money%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.add_take_money WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', NEW.id_reversed_transaction), 'add_take_money', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'add_take_money', o.id);
  END IF;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.id_staff := o.id_staff;
  NEW.is_tip_payout := o.is_tip_payout;
  NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_add_take_money_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_add_take_money_reverse() FROM PUBLIC;

CREATE TRIGGER trg_add_take_money_reverse BEFORE INSERT ON public.add_take_money
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NOT NULL) EXECUTE FUNCTION public.fn_add_take_money_reverse();

-- triggers/fn_business_create_invoice_counter.sql
CREATE FUNCTION public.fn_business_create_invoice_counter()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_invoice_counter (id, id_business, counter)
  VALUES (NEW.id, NEW.id, 0)
  ON CONFLICT (id_business) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_create_invoice_counter() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_create_invoice_counter() FROM PUBLIC;

CREATE TRIGGER trg_business_create_invoice_counter AFTER INSERT ON public.business
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_create_invoice_counter();

-- triggers/fn_business_create_owner_staff.sql
CREATE FUNCTION public.fn_business_create_owner_staff()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.staff (id_business, username, password_hash, is_admin, is_active, is_deleted)
  VALUES (NEW.id, NULL, NULL, true, true, false);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_create_owner_staff() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_create_owner_staff() FROM PUBLIC;

CREATE TRIGGER trg_business_create_owner_staff AFTER INSERT ON public.business
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_create_owner_staff();

-- triggers/fn_business_create_sync_state.sql
CREATE FUNCTION public.fn_business_create_sync_state()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_sync (id_business) VALUES (NEW.id) ON CONFLICT (id_business) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_create_sync_state() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_create_sync_state() FROM PUBLIC;

CREATE TRIGGER trg_business_create_sync_state AFTER INSERT ON public.business
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_create_sync_state();

-- triggers/fn_business_customer_block_delete.sql
CREATE FUNCTION public.fn_business_customer_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
    pg_catalog.format('business_customer %s.%s cannot be hard-deleted; set is_deleted instead', OLD.id_business, OLD.id), 'business_customer', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_customer_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_customer_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_business_customer_block_delete BEFORE DELETE ON public.business_customer
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_customer_block_delete();

-- triggers/fn_business_customer_debt.sql
CREATE FUNCTION public.fn_business_customer_debt()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  UPDATE public.business_customer
     SET debt = debt + CASE NEW.type WHEN 'debt' THEN NEW.amount_in_base_currency ELSE -NEW.amount_in_base_currency END
   WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_customer_debt() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_customer_debt() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_customer_debt AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type IN ('debt', 'debt_payment', 'debt_write_off')) EXECUTE FUNCTION public.fn_business_customer_debt();

-- triggers/fn_business_lock_type.sql
CREATE FUNCTION public.fn_business_lock_type()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('BUSINESS_TYPE_LOCKED', pg_catalog.format('business %s: its business type cannot change', NEW.id), 'business', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_lock_type() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_lock_type() FROM PUBLIC;

CREATE TRIGGER trg_business_lock_type BEFORE UPDATE ON public.business
  FOR EACH ROW WHEN (OLD.id_business_type IS DISTINCT FROM NEW.id_business_type)
  EXECUTE FUNCTION public.fn_business_lock_type();

-- triggers/fn_business_summary_no_negative_balance.sql
CREATE FUNCTION public.fn_business_summary_no_negative_balance()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF COALESCE(pg_catalog.current_setting('app.reconcile', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  PERFORM public.fn_raise('INSUFFICIENT_FUNDS',
    pg_catalog.format('insufficient funds in currency %s (business %s): the drawer would be %s', NEW.id_currency, NEW.id_business, NEW.balance),
    'business_summary', NEW.id_currency);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_no_negative_balance() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_no_negative_balance() FROM PUBLIC;

CREATE TRIGGER trg_business_summary_no_negative_balance BEFORE UPDATE ON public.business_summary
  FOR EACH ROW WHEN (NEW.balance < 0 AND NEW.balance < OLD.balance) EXECUTE FUNCTION public.fn_business_summary_no_negative_balance();

-- triggers/fn_business_summary_no_negative_tips.sql
CREATE FUNCTION public.fn_business_summary_no_negative_tips()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('TIPS_EXCEEDED',
    pg_catalog.format('tips handed out in currency %s (business %s) would be more than collected', NEW.id_currency, NEW.id_business),
    'business_summary', NEW.id_currency);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_no_negative_tips() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_no_negative_tips() FROM PUBLIC;

CREATE TRIGGER trg_business_summary_no_negative_tips BEFORE UPDATE ON public.business_summary
  FOR EACH ROW WHEN (NEW.tips < 0 AND OLD.tips >= 0) EXECUTE FUNCTION public.fn_business_summary_no_negative_tips();

-- triggers/fn_business_summary_recompute.sql
CREATE FUNCTION public.fn_business_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE d_balance bigint := 0; d_tips bigint := 0; d_debt bigint := 0; d_cdebt bigint := 0;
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

CREATE TRIGGER trg_business_supplier_summary_summary AFTER UPDATE ON public.business_supplier_summary
  FOR EACH ROW WHEN (NEW.total_due IS DISTINCT FROM OLD.total_due) EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_reservation_transaction_summary AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_invoice_transaction_summary AFTER INSERT ON public.invoice_transaction
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_add_take_money_summary AFTER INSERT ON public.add_take_money
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_expenditure_summary AFTER INSERT ON public.expenditure
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_summary_recompute();

-- triggers/fn_currency_base_only_at_signup.sql
CREATE FUNCTION public.fn_currency_base_only_at_signup()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business) THEN
    PERFORM public.fn_raise('BASE_CURRENCY_LOCKED',
      pg_catalog.format('business %s already has a base currency', NEW.id_business), 'currency', NULL);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_currency_base_only_at_signup() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_base_only_at_signup() FROM PUBLIC;

CREATE TRIGGER trg_currency_base_only_at_signup BEFORE INSERT ON public.currency
  FOR EACH ROW WHEN (NEW.is_base) EXECUTE FUNCTION public.fn_currency_base_only_at_signup();

-- triggers/fn_currency_create_summaries.sql
CREATE FUNCTION public.fn_currency_create_summaries()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_summary (id_business, id_currency) VALUES (NEW.id_business, NEW.id)
  ON CONFLICT (id_business, id_currency) DO NOTHING;
  INSERT INTO public.business_supplier_summary (id_business, id_supplier, id_currency)
  SELECT NEW.id_business, s.id, NEW.id FROM public.supplier s WHERE s.id_business = NEW.id_business
  ON CONFLICT (id_business, id_supplier, id_currency) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_currency_create_summaries() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_create_summaries() FROM PUBLIC;

CREATE TRIGGER trg_currency_create_summaries AFTER INSERT ON public.currency
  FOR EACH ROW EXECUTE FUNCTION public.fn_currency_create_summaries();

-- triggers/fn_currency_guard_delete.sql
CREATE FUNCTION public.fn_currency_guard_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF OLD.is_base THEN
    PERFORM public.fn_raise('BASE_CURRENCY_DELETE',
      pg_catalog.format('currency %s is the base currency of business %s and cannot be deleted', OLD.code, OLD.id_business), 'currency', OLD.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business_summary WHERE id_business = OLD.id_business AND id_currency = OLD.id
               AND (balance <> 0 OR debt <> 0 OR customer_debt <> 0 OR tips <> 0))
  OR EXISTS (SELECT 1 FROM public.business_supplier_summary WHERE id_business = OLD.id_business AND id_currency = OLD.id
               AND (total_due <> 0 OR total_due_base <> 0)) THEN
    PERFORM public.fn_raise('CURRENCY_IN_USE',
      pg_catalog.format('currency %s of business %s still has totals that are not 0', OLD.code, OLD.id_business), 'currency', OLD.id);
  END IF;
  RETURN OLD;
END
$$;
ALTER FUNCTION public.fn_currency_guard_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_guard_delete() FROM PUBLIC;

CREATE TRIGGER trg_currency_guard_delete BEFORE DELETE ON public.currency
  FOR EACH ROW EXECUTE FUNCTION public.fn_currency_guard_delete();

-- triggers/fn_currency_lock_base.sql
CREATE FUNCTION public.fn_currency_lock_base()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  PERFORM public.fn_raise('BASE_CURRENCY_LOCKED',
    pg_catalog.format('business %s: which currency is the base can never change', NEW.id_business), 'currency', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_currency_lock_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_lock_base() FROM PUBLIC;

CREATE TRIGGER trg_currency_lock_base BEFORE UPDATE OF is_base ON public.currency
  FOR EACH ROW WHEN (OLD.is_base IS DISTINCT FROM NEW.is_base) EXECUTE FUNCTION public.fn_currency_lock_base();

-- triggers/fn_currency_lock_fields.sql
CREATE FUNCTION public.fn_currency_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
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
               AND NEW.id IN (id_currency_from, id_currency_to))
  OR (OLD.is_base AND public.fn_business_has_records(NEW.id_business)) THEN
    PERFORM public.fn_raise('CURRENCY_LOCKED',
      pg_catalog.format('currency %s.%s: code and decimal places cannot change once it is used', NEW.id_business, OLD.code),
      'currency', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_currency_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_currency_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_currency_lock_fields BEFORE UPDATE ON public.currency
  FOR EACH ROW WHEN (OLD.code IS DISTINCT FROM NEW.code OR OLD.decimal_places IS DISTINCT FROM NEW.decimal_places)
  EXECUTE FUNCTION public.fn_currency_lock_fields();

-- triggers/fn_exchange_rate_history.sql
CREATE FUNCTION public.fn_exchange_rate_history()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.exchange_rate_history (id_business, id_currency_from, id_currency_to, rate, id_staff, changed_at)
  VALUES (NEW.id_business, NEW.id_currency_from, NEW.id_currency_to, NEW.rate, NEW.updated_by_staff, pg_catalog.now());
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_exchange_rate_history() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_exchange_rate_history() FROM PUBLIC;

CREATE TRIGGER trg_exchange_rate_history AFTER INSERT OR UPDATE ON public.exchange_rate
  FOR EACH ROW EXECUTE FUNCTION public.fn_exchange_rate_history();

-- triggers/fn_expenditure_fill_base.sql
CREATE FUNCTION public.fn_expenditure_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_pay_dec integer; v_base_dec integer;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  SELECT ci.decimal_places, cb.decimal_places INTO v_pay_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_expenditure_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_expenditure_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_expenditure_fill_base BEFORE INSERT ON public.expenditure
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NULL) EXECUTE FUNCTION public.fn_expenditure_fill_base();

-- triggers/fn_expenditure_reverse.sql
CREATE FUNCTION public.fn_expenditure_reverse()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE o public.expenditure%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.expenditure WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', NEW.id_reversed_transaction), 'expenditure', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'expenditure', o.id);
  END IF;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.id_staff := o.id_staff;
  NEW.id_expenditure_type := o.id_expenditure_type; NEW.id_staff_receiver := o.id_staff_receiver;
  NEW.recipient_name := o.recipient_name; NEW.payment_method := o.payment_method;
  NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_expenditure_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_expenditure_reverse() FROM PUBLIC;

CREATE TRIGGER trg_expenditure_reverse BEFORE INSERT ON public.expenditure
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NOT NULL) EXECUTE FUNCTION public.fn_expenditure_reverse();

-- triggers/fn_invoice_apply_stock.sql
CREATE FUNCTION public.fn_invoice_apply_stock()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; d_total bigint := 0; d_base bigint := 0;
  b public.product_finish%ROWTYPE; m record;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN                      -- B: a return
    SELECT * INTO b FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
    IF b.id_invoice IS NULL THEN RETURN NULL; END IF;
    d_total := -pg_catalog.round(NEW.quantity * b.cost)::bigint;
    d_base  := -pg_catalog.round(NEW.quantity * b.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := b.id_invoice;
  ELSIF TG_OP = 'INSERT' THEN                                             -- A: batch saved
    d_total := pg_catalog.round(NEW.quantity * NEW.cost)::bigint;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  ELSIF TG_OP = 'DELETE' THEN                                             -- A: batch deleted
    d_total := -pg_catalog.round(OLD.quantity * OLD.cost)::bigint;
    d_base  := -pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE                                                                    -- C: corrected batch
    d_total := pg_catalog.round(NEW.quantity * NEW.cost)::bigint - pg_catalog.round(OLD.quantity * OLD.cost)::bigint;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint - pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    FOR m IN SELECT quantity FROM public.product_finish_movement
              WHERE id_business = NEW.id_business AND id_product_finish = NEW.id AND type = 'returned_to_supplier' LOOP
      d_total := d_total + pg_catalog.round(m.quantity * OLD.cost)::bigint - pg_catalog.round(m.quantity * NEW.cost)::bigint;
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
ALTER FUNCTION public.fn_invoice_apply_stock() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_apply_stock() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_invoice_insert AFTER INSERT ON public.product_finish
  FOR EACH ROW WHEN (NEW.id_invoice IS NOT NULL) EXECUTE FUNCTION public.fn_invoice_apply_stock();
CREATE TRIGGER trg_product_finish_invoice_delete AFTER DELETE ON public.product_finish
  FOR EACH ROW WHEN (OLD.id_invoice IS NOT NULL) EXECUTE FUNCTION public.fn_invoice_apply_stock();
CREATE TRIGGER trg_product_finish_invoice_update AFTER UPDATE ON public.product_finish
  FOR EACH ROW WHEN (NEW.id_invoice IS NOT NULL AND (OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.cost IS DISTINCT FROM NEW.cost))
  EXECUTE FUNCTION public.fn_invoice_apply_stock();
CREATE TRIGGER trg_product_finish_movement_invoice AFTER INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN (NEW.type = 'returned_to_supplier') EXECUTE FUNCTION public.fn_invoice_apply_stock();

-- triggers/fn_invoice_assign_number.sql
CREATE FUNCTION public.fn_invoice_assign_number()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_invoice_counter (id, id_business, counter)
  VALUES (NEW.id_business, NEW.id_business, 1)
  ON CONFLICT (id_business) DO UPDATE SET counter = public.business_invoice_counter.counter + 1
  RETURNING counter INTO NEW.inv_num;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_assign_number() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_assign_number() FROM PUBLIC;

CREATE TRIGGER trg_invoice_assign_number BEFORE INSERT ON public.invoice
  FOR EACH ROW EXECUTE FUNCTION public.fn_invoice_assign_number();

-- triggers/fn_invoice_lock_fields.sql
CREATE FUNCTION public.fn_invoice_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('INVOICE_LOCKED',
    pg_catalog.format('invoice %s.%s: supplier, currency, rate and number cannot change', NEW.id_business, NEW.id), 'invoice', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_invoice_lock_fields BEFORE UPDATE ON public.invoice
  FOR EACH ROW WHEN (OLD.id_supplier IS DISTINCT FROM NEW.id_supplier OR OLD.id_currency IS DISTINCT FROM NEW.id_currency
                     OR OLD.exchange_rate IS DISTINCT FROM NEW.exchange_rate OR OLD.inv_num IS DISTINCT FROM NEW.inv_num)
  EXECUTE FUNCTION public.fn_invoice_lock_fields();

-- triggers/fn_invoice_recompute_amount_paid.sql
CREATE FUNCTION public.fn_invoice_recompute_amount_paid()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE i public.invoice%ROWTYPE; v_paid bigint; v_inv_dec integer; v_base_dec integer;
BEGIN
  SELECT * INTO i FROM public.invoice WHERE id_business = NEW.id_business AND id = NEW.id_invoice FOR UPDATE;
  v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction
                       WHERE id_business = NEW.id_business AND id_invoice = NEW.id_invoice), 0);
  SELECT ci.decimal_places, cb.decimal_places INTO v_inv_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = i.id_currency;
  UPDATE public.invoice SET amount_paid = v_paid,
         amount_paid_base = public.fn_to_base(v_paid, i.exchange_rate, v_inv_dec, v_base_dec)
   WHERE id_business = NEW.id_business AND id = NEW.id_invoice;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_recompute_amount_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_recompute_amount_paid() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_paid AFTER INSERT ON public.invoice_transaction
  FOR EACH ROW EXECUTE FUNCTION public.fn_invoice_recompute_amount_paid();

-- triggers/fn_invoice_recompute_final_total.sql
CREATE FUNCTION public.fn_invoice_recompute_final_total()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; i public.invoice%ROWTYPE; dsc public.invoice_discount%ROWTYPE;
  v_final bigint; v_inv_dec integer; v_base_dec integer;
BEGIN
  IF TG_TABLE_NAME = 'invoice' THEN v_biz := NEW.id_business; v_inv := NEW.id;
  ELSIF TG_OP = 'DELETE' THEN v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  SELECT * INTO i FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  SELECT * INTO dsc FROM public.invoice_discount WHERE id_business = v_biz AND id_invoice = v_inv;
  v_final := public.discount_applied(i.total, dsc.type, dsc.value);
  SELECT ci.decimal_places, cb.decimal_places INTO v_inv_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = v_biz AND ci.id = i.id_currency;
  UPDATE public.invoice SET final_total = v_final,
         final_total_base = public.fn_to_base(v_final, i.exchange_rate, v_inv_dec, v_base_dec)
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_recompute_final_total() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_recompute_final_total() FROM PUBLIC;

CREATE TRIGGER trg_invoice_recompute_final_total AFTER UPDATE ON public.invoice
  FOR EACH ROW WHEN (OLD.total IS DISTINCT FROM NEW.total) EXECUTE FUNCTION public.fn_invoice_recompute_final_total();
CREATE TRIGGER trg_invoice_discount_recompute AFTER INSERT OR UPDATE OR DELETE ON public.invoice_discount
  FOR EACH ROW EXECUTE FUNCTION public.fn_invoice_recompute_final_total();

-- triggers/fn_invoice_set_is_paid.sql
CREATE FUNCTION public.fn_invoice_set_is_paid()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.is_paid := COALESCE(NEW.amount_paid, 0) >= COALESCE(NEW.final_total, 0);
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_set_is_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_set_is_paid() FROM PUBLIC;

CREATE TRIGGER trg_invoice_set_is_paid BEFORE INSERT OR UPDATE ON public.invoice
  FOR EACH ROW EXECUTE FUNCTION public.fn_invoice_set_is_paid();

-- triggers/fn_invoice_transaction_fill_base.sql
CREATE FUNCTION public.fn_invoice_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_pay_dec integer; v_base_dec integer; v_inv_cur bigint; v_inv_dec integer; v_left bigint; v_inv_rate numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  SELECT ci.decimal_places, cb.decimal_places INTO v_pay_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);
  SELECT i.id_currency, ci.decimal_places, i.final_total - i.amount_paid INTO v_inv_cur, v_inv_dec, v_left
    FROM public.invoice i JOIN public.currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
   WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice
     FOR UPDATE OF i;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
  END IF;
  IF NEW.id_currency = v_inv_cur THEN
    NEW.amount_in_invoice_currency := NEW.amount;
  ELSE
    v_inv_rate := public.fn_current_rate(NEW.id_business, v_inv_cur);
    NEW.amount_in_invoice_currency := public.fn_from_base(NEW.amount_in_base_currency, v_inv_rate, v_base_dec, v_inv_dec);
    IF NEW.type = 'payment' AND NEW.amount_in_invoice_currency > v_left
       AND public.fn_from_base(public.fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec),
                               v_inv_rate, v_base_dec, v_inv_dec) < v_left THEN
      NEW.amount_in_invoice_currency := v_left;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_fill_base BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NULL) EXECUTE FUNCTION public.fn_invoice_transaction_fill_base();

-- triggers/fn_invoice_transaction_overpay.sql
CREATE FUNCTION public.fn_invoice_transaction_overpay()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  o public.invoice_transaction%ROWTYPE; v_type public.invoice_transaction_type; v_inv bigint; v_amt bigint;
  v_final bigint; v_paid bigint;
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

CREATE TRIGGER trg_invoice_transaction_overpay BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW EXECUTE FUNCTION public.fn_invoice_transaction_overpay();

-- triggers/fn_invoice_transaction_reverse.sql
CREATE FUNCTION public.fn_invoice_transaction_reverse()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE o public.invoice_transaction%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier payment %s not found', NEW.id_reversed_transaction), 'invoice_transaction', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'invoice_transaction', o.id);
  END IF;
  NEW.type := o.type; NEW.id_supplier := o.id_supplier; NEW.id_invoice := o.id_invoice;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.payment_method := o.payment_method;
  NEW.id_staff := o.id_staff; NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  NEW.amount_in_invoice_currency := -o.amount_in_invoice_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_invoice_transaction_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_transaction_reverse() FROM PUBLIC;

CREATE TRIGGER trg_invoice_transaction_reverse BEFORE INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NOT NULL) EXECUTE FUNCTION public.fn_invoice_transaction_reverse();

-- triggers/fn_order_status_update_cache.sql
CREATE FUNCTION public.fn_order_status_update_cache()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  UPDATE public.customer_order_tracking SET status = NEW.status
   WHERE id_business = NEW.id_business AND id = NEW.id_customer_order_tracking;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_order_status_update_cache() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_order_status_update_cache() FROM PUBLIC;

CREATE TRIGGER trg_order_status_update_cache AFTER INSERT ON public.order_status
  FOR EACH ROW EXECUTE FUNCTION public.fn_order_status_update_cache();

-- triggers/fn_order_status_validate_transition.sql
CREATE FUNCTION public.fn_order_status_validate_transition()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_curr public.order_step; v_type public.order_type;
BEGIN
  SELECT status, order_type INTO v_curr, v_type FROM public.customer_order_tracking
   WHERE id_business = NEW.id_business AND id = NEW.id_customer_order_tracking FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('order tracking %s not found', NEW.id_customer_order_tracking),
      'customer_order_tracking', NEW.id_customer_order_tracking);
  END IF;
  IF (v_curr IS NULL AND NEW.status = 'preparing')
     OR (v_curr = 'preparing' AND NEW.status = 'done')
     OR (v_curr = 'done' AND NEW.status = 'shipping' AND v_type = 'delivery')
     OR (v_curr = 'done' AND NEW.status = 'picked_up' AND v_type = 'takeaway')
     OR (v_curr = 'shipping' AND NEW.status = 'delivered' AND v_type = 'delivery')
     OR (v_curr IN ('preparing', 'done') AND NEW.status = 'cancelled') THEN
    RETURN NEW;
  END IF;
  PERFORM public.fn_raise('STATUS_ALREADY_CHANGED',
    pg_catalog.format('invalid order step %s -> %s for %s', COALESCE(v_curr::text, 'none'), NEW.status, v_type),
    'customer_order_tracking', NEW.id_customer_order_tracking);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_order_status_validate_transition() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_order_status_validate_transition() FROM PUBLIC;

CREATE TRIGGER trg_order_status_validate_transition BEFORE INSERT ON public.order_status
  FOR EACH ROW EXECUTE FUNCTION public.fn_order_status_validate_transition();

-- triggers/fn_product_apply_item_left.sql
CREATE FUNCTION public.fn_product_apply_item_left()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  d numeric;
  r public.product_finish%ROWTYPE;
BEGIN
  IF TG_OP = 'INSERT' THEN d := NEW.item_left; r := NEW;
  ELSIF TG_OP = 'DELETE' THEN d := -OLD.item_left; r := OLD;
  ELSE d := NEW.item_left - OLD.item_left; r := NEW;
  END IF;
  UPDATE public.product SET item_left = item_left + d WHERE id_business = r.id_business AND id = r.id_product;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_apply_item_left() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_apply_item_left() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_item_left_insert AFTER INSERT ON public.product_finish
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_apply_item_left();
CREATE TRIGGER trg_product_finish_item_left_delete AFTER DELETE ON public.product_finish
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_apply_item_left();
CREATE TRIGGER trg_product_finish_item_left_update AFTER UPDATE ON public.product_finish
  FOR EACH ROW WHEN (OLD.item_left IS DISTINCT FROM NEW.item_left) EXECUTE FUNCTION public.fn_product_apply_item_left();

-- triggers/fn_product_finish_apply_movement.sql
CREATE FUNCTION public.fn_product_finish_apply_movement()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_qty numeric; v_left numeric;
BEGIN
  SELECT quantity INTO v_qty FROM public.product_finish
   WHERE id_business = NEW.id_business AND id = NEW.id_product_finish FOR UPDATE;
  v_left := v_qty - COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                               WHERE id_business = NEW.id_business AND id_product_finish = NEW.id_product_finish), 0);
  IF v_left < 0 THEN
    PERFORM public.fn_raise('INSUFFICIENT_STOCK',
      pg_catalog.format('batch %s.%s would go negative: only %s left', NEW.id_business, NEW.id_product_finish, v_left + NEW.quantity),
      'product_finish', NEW.id_product_finish);
  END IF;
  UPDATE public.product_finish SET item_left = v_left WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_finish_apply_movement() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_apply_movement() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_movement_apply AFTER INSERT ON public.product_finish_movement
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_finish_apply_movement();

-- triggers/fn_product_finish_block_delete.sql
CREATE FUNCTION public.fn_product_finish_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.product_finish_movement WHERE id_business = OLD.id_business AND id_product_finish = OLD.id) THEN
    PERFORM public.fn_raise('BATCH_HAS_MOVEMENTS',
      pg_catalog.format('cannot delete batch %s.%s: stock already moved from it', OLD.id_business, OLD.id), 'product_finish', OLD.id);
  END IF;
  RETURN OLD;
END
$$;
ALTER FUNCTION public.fn_product_finish_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_block_delete BEFORE DELETE ON public.product_finish
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_finish_block_delete();

-- triggers/fn_product_finish_init_item_left.sql
CREATE FUNCTION public.fn_product_finish_init_item_left()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF (SELECT is_prepared FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id_product) THEN
      PERFORM public.fn_raise('PRODUCT_IS_PREPARED',
        pg_catalog.format('product %s is made in the kitchen and has no stock', NEW.id_product), 'product', NEW.id_product);
    END IF;
    NEW.item_left := NEW.quantity;
  ELSE
    NEW.item_left := NEW.quantity - COALESCE((SELECT SUM(m.quantity) FROM public.product_finish_movement m
                                               WHERE m.id_business = NEW.id_business AND m.id_product_finish = NEW.id), 0);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_init_item_left() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_init_item_left() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_init_item_left_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_finish_init_item_left();
CREATE TRIGGER trg_product_finish_init_item_left_update BEFORE UPDATE OF quantity ON public.product_finish
  FOR EACH ROW WHEN (OLD.quantity IS DISTINCT FROM NEW.quantity) EXECUTE FUNCTION public.fn_product_finish_init_item_left();

-- triggers/fn_product_finish_lock_fields.sql
CREATE FUNCTION public.fn_product_finish_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_product IS DISTINCT FROM OLD.id_product OR NEW.source IS DISTINCT FROM OLD.source
     OR NEW.id_invoice IS DISTINCT FROM OLD.id_invoice
     OR COALESCE(pg_catalog.current_setting('app.correct_batch', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BATCH_LOCKED',
      pg_catalog.format('batch %s.%s: product, source and invoice cannot change; quantity and cost only through correct_batch', NEW.id_business, NEW.id),
      'product_finish', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_lock_fields BEFORE UPDATE ON public.product_finish
  FOR EACH ROW WHEN (OLD.id_product IS DISTINCT FROM NEW.id_product OR OLD.source IS DISTINCT FROM NEW.source
                     OR OLD.id_invoice IS DISTINCT FROM NEW.id_invoice OR OLD.quantity IS DISTINCT FROM NEW.quantity
                     OR OLD.cost IS DISTINCT FROM NEW.cost OR OLD.cost_base IS DISTINCT FROM NEW.cost_base)
  EXECUTE FUNCTION public.fn_product_finish_lock_fields();

-- triggers/fn_product_finish_movement_reverse.sql
CREATE FUNCTION public.fn_product_finish_movement_reverse()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE o public.product_finish_movement%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = NEW.id_business AND id = NEW.id_reversed_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', NEW.id_reversed_movement), 'product_finish_movement', NEW.id_reversed_movement);
  END IF;
  IF o.id_reversed_movement IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('movement %s is itself a reversal', o.id), 'product_finish_movement', o.id);
  END IF;
  IF o.id_reservation_order IS NOT NULL AND pg_catalog.pg_trigger_depth() = 1 THEN
    PERFORM public.fn_raise('MOVEMENT_LINKED',
      pg_catalog.format('movement %s belongs to an order line; cancel the line instead', o.id), 'product_finish_movement', o.id);
  END IF;
  NEW.id_product_finish := o.id_product_finish;
  NEW.type := o.type;
  NEW.quantity := -o.quantity;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_movement_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_movement_reverse() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_movement_reverse BEFORE INSERT ON public.product_finish_movement
  FOR EACH ROW WHEN (NEW.id_reversed_movement IS NOT NULL) EXECUTE FUNCTION public.fn_product_finish_movement_reverse();

-- triggers/fn_product_finish_set_cost_base.sql
CREATE FUNCTION public.fn_product_finish_set_cost_base()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_rate numeric; v_inv_dec integer; v_base_dec integer;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  IF NEW.source = 'purchase' THEN
    SELECT i.exchange_rate, ci.decimal_places, cb.decimal_places INTO v_rate, v_inv_dec, v_base_dec
      FROM public.invoice i
      JOIN public.currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
      JOIN public.currency cb ON cb.id_business = i.id_business AND cb.is_base
     WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
    END IF;
    NEW.cost_base := public.fn_to_base(NEW.cost, v_rate, v_inv_dec, v_base_dec);
  ELSE
    NEW.cost_base := NEW.cost;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_set_cost_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_set_cost_base() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_set_cost_base_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_finish_set_cost_base();
CREATE TRIGGER trg_product_finish_set_cost_base_update BEFORE UPDATE OF cost ON public.product_finish
  FOR EACH ROW WHEN (OLD.cost IS DISTINCT FROM NEW.cost) EXECUTE FUNCTION public.fn_product_finish_set_cost_base();

-- triggers/fn_product_img_cap.sql
CREATE FUNCTION public.fn_product_img_cap()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id_product FOR UPDATE;
  IF (SELECT pg_catalog.count(*) FROM public.product_img WHERE id_business = NEW.id_business AND id_product = NEW.id_product) >= 3 THEN
    PERFORM public.fn_raise('MAX_IMAGES', pg_catalog.format('product %s already has 3 images', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_img_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_img_cap() FROM PUBLIC;

CREATE TRIGGER trg_product_img_cap BEFORE INSERT ON public.product_img
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_img_cap();

-- triggers/fn_product_lock_fields.sql
CREATE FUNCTION public.fn_product_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.product WHERE id_business = NEW.id_business AND id = NEW.id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.product_finish WHERE id_business = NEW.id_business AND id_product = NEW.id)
  OR EXISTS (SELECT 1 FROM public.product_prep WHERE id_business = NEW.id_business AND id_product = NEW.id)
  OR EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = NEW.id_business AND id_product = NEW.id) THEN
    PERFORM public.fn_raise('PRODUCT_LOCKED',
      pg_catalog.format('product %s.%s: unit and prepared/finished cannot change once it has stock, a cost or a sale', NEW.id_business, NEW.id),
      'product', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_product_lock_fields BEFORE UPDATE ON public.product
  FOR EACH ROW WHEN (OLD.unit IS DISTINCT FROM NEW.unit OR OLD.is_prepared IS DISTINCT FROM NEW.is_prepared)
  EXECUTE FUNCTION public.fn_product_lock_fields();

-- triggers/fn_product_price_history.sql
CREATE FUNCTION public.fn_product_price_history()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.product_price_history (id_business, id_product, price, id_staff, changed_at)
  VALUES (NEW.id_business, NEW.id_product, NEW.price, NEW.updated_by_staff, pg_catalog.now());
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_product_price_history() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_price_history() FROM PUBLIC;

CREATE TRIGGER trg_product_price_history AFTER INSERT OR UPDATE ON public.product_price
  FOR EACH ROW EXECUTE FUNCTION public.fn_product_price_history();

-- triggers/fn_reservation_apply_line.sql
CREATE FUNCTION public.fn_reservation_apply_line()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_sign integer; v_sell bigint; v_cost bigint; v_dcost bigint; r public.reservation%ROWTYPE;
  dsc public.reservation_discount%ROWTYPE; v_total bigint; v_final bigint;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  IF TG_OP = 'UPDATE' AND NOT (OLD.is_deleted = false AND NEW.is_deleted = true) THEN
    -- correct_batch changed price_buy: only the profit moves (the customer pays price_sell)
    v_dcost := pg_catalog.round(NEW.quantity * NEW.price_buy)::bigint - pg_catalog.round(OLD.quantity * OLD.price_buy)::bigint;
    UPDATE public.reservation SET profit = profit - v_dcost, final_profit = final_profit - v_dcost, updated_at = pg_catalog.now()
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
    RETURN NULL;
  END IF;
  v_sign := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  v_sell := pg_catalog.round(NEW.quantity * NEW.price_sell)::bigint;
  v_cost := pg_catalog.round(NEW.quantity * NEW.price_buy)::bigint;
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

CREATE TRIGGER trg_reservation_order_apply_insert AFTER INSERT ON public.reservation_order
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_apply_line();
CREATE TRIGGER trg_reservation_order_apply_cancel AFTER UPDATE ON public.reservation_order
  FOR EACH ROW WHEN (OLD.is_deleted = false AND NEW.is_deleted = true) EXECUTE FUNCTION public.fn_reservation_apply_line();
CREATE TRIGGER trg_reservation_order_apply_cost AFTER UPDATE ON public.reservation_order
  FOR EACH ROW WHEN (OLD.price_buy IS DISTINCT FROM NEW.price_buy AND NEW.is_deleted = false)
  EXECUTE FUNCTION public.fn_reservation_apply_line();

-- triggers/fn_reservation_block_delete.sql
CREATE FUNCTION public.fn_reservation_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
    pg_catalog.format('reservation %s.%s is a bill with money attached and cannot be deleted; close it with close_bill', OLD.id_business, OLD.id), 'reservation', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_block_delete BEFORE DELETE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_block_delete();

-- triggers/fn_reservation_block_orphan_children.sql
CREATE FUNCTION public.fn_reservation_block_orphan_children()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = OLD.id_business AND id_reservation = OLD.id)
  OR EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = OLD.id_business AND id_reservation = OLD.id) THEN
    PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
      pg_catalog.format('reservation %s.%s has dependent rows and cannot be deleted', OLD.id_business, OLD.id), 'reservation', OLD.id);
  END IF;
  RETURN OLD;
END
$$;
ALTER FUNCTION public.fn_reservation_block_orphan_children() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_block_orphan_children() FROM PUBLIC;

CREATE TRIGGER trg_reservation_block_orphan_children BEFORE DELETE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_block_orphan_children();

-- triggers/fn_reservation_check_balance.sql
CREATE FUNCTION public.fn_reservation_check_balance()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE r public.reservation%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id;
  IF r.is_discharged AND r.paid <> r.final_total THEN
    PERFORM public.fn_raise('BILL_CLOSED',
      pg_catalog.format('closed bill %s.%s must stay balanced: total %s, paid %s', r.id_business, r.id, r.final_total, r.paid),
      'reservation', r.id);
  END IF;
  IF r.paid < 0 THEN
    PERFORM public.fn_raise('REFUND_TOO_BIG', pg_catalog.format('bill %s.%s: paid would be %s, below zero', r.id_business, r.id, r.paid),
      'reservation', r.id);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_check_balance() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_check_balance() FROM PUBLIC;

CREATE CONSTRAINT TRIGGER trg_reservation_check_balance AFTER INSERT OR UPDATE ON public.reservation
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_check_balance();

-- triggers/fn_reservation_order_block_delete.sql
CREATE FUNCTION public.fn_reservation_order_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
    pg_catalog.format('reservation_order %s.%s cannot be hard-deleted; cancel it with cancel_order_line', OLD.id_business, OLD.id), 'reservation_order', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_block_delete BEFORE DELETE ON public.reservation_order
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_block_delete();

-- triggers/fn_reservation_order_block_undelete.sql
CREATE FUNCTION public.fn_reservation_order_block_undelete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('LINE_ALREADY_CANCELLED',
    pg_catalog.format('order line %s.%s is already cancelled and cannot change', NEW.id_business, NEW.id), 'reservation_order', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_block_undelete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_block_undelete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_block_undelete BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN (OLD.is_deleted AND (NEW.is_deleted = false OR NEW.is_wasted IS DISTINCT FROM OLD.is_wasted
                     OR NEW.deleted_by_staff IS DISTINCT FROM OLD.deleted_by_staff OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at))
  EXECUTE FUNCTION public.fn_reservation_order_block_undelete();

-- triggers/fn_reservation_order_lock_fields.sql
CREATE FUNCTION public.fn_reservation_order_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_reservation IS DISTINCT FROM OLD.id_reservation OR NEW.id_product IS DISTINCT FROM OLD.id_product
     OR NEW.quantity IS DISTINCT FROM OLD.quantity OR NEW.price_sell IS DISTINCT FROM OLD.price_sell
     OR NEW.id_product_finish IS DISTINCT FROM OLD.id_product_finish OR NEW.id_product_prep IS DISTINCT FROM OLD.id_product_prep
     OR NEW.parent_order_id IS DISTINCT FROM OLD.parent_order_id
     OR COALESCE(pg_catalog.current_setting('app.correct_batch', true), '') <> 'on' THEN
    PERFORM public.fn_raise('LINE_LOCKED',
      pg_catalog.format('order line %s.%s: bill, product, quantity, prices and batch cannot change', NEW.id_business, NEW.id),
      'reservation_order', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_lock_fields() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_lock_fields BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN (OLD.id_reservation IS DISTINCT FROM NEW.id_reservation OR OLD.id_product IS DISTINCT FROM NEW.id_product
                     OR OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.price_sell IS DISTINCT FROM NEW.price_sell
                     OR OLD.price_buy IS DISTINCT FROM NEW.price_buy OR OLD.id_product_finish IS DISTINCT FROM NEW.id_product_finish
                     OR OLD.id_product_prep IS DISTINCT FROM NEW.id_product_prep OR OLD.parent_order_id IS DISTINCT FROM NEW.parent_order_id)
  EXECUTE FUNCTION public.fn_reservation_order_lock_fields();

-- triggers/fn_reservation_order_soft_delete.sql
CREATE FUNCTION public.fn_reservation_order_soft_delete()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE m record;
BEGIN
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  IF NEW.parent_order_id IS NOT NULL AND pg_catalog.pg_trigger_depth() = 1 THEN
    PERFORM public.fn_raise('SPLIT_CHILD',
      pg_catalog.format('cannot cancel split child %s.%s on its own; cancel line %s', NEW.id_business, NEW.id, NEW.parent_order_id),
      'reservation_order', NEW.id);
  END IF;
  IF NEW.parent_order_id IS NULL THEN
    UPDATE public.reservation_order
       SET is_deleted = true, is_wasted = NEW.is_wasted, deleted_by_staff = NEW.deleted_by_staff
     WHERE id_business = NEW.id_business AND parent_order_id = NEW.id AND is_deleted = false;
  END IF;
  FOR m IN
    SELECT pm.id, pm.id_product_finish, pm.quantity FROM public.product_finish_movement pm
     WHERE pm.id_business = NEW.id_business AND pm.id_reservation_order = NEW.id AND pm.type = 'sold'
       AND pm.quantity > 0
       AND NOT EXISTS (SELECT 1 FROM public.product_finish_movement r
                        WHERE r.id_business = pm.id_business AND r.id_reversed_movement = pm.id)
  LOOP
    INSERT INTO public.product_finish_movement
      (id_business, id_product_finish, type, quantity, id_staff, id_reversed_movement, id_reservation_order, note)
    VALUES (NEW.id_business, m.id_product_finish, 'sold', -m.quantity, NULL, m.id, NEW.id, 'auto-reversal: order line cancelled');
    IF NEW.is_wasted THEN
      INSERT INTO public.product_finish_movement
        (id_business, id_product_finish, type, quantity, id_staff, id_reservation_order, note)
      VALUES (NEW.id_business, m.id_product_finish, 'damaged', m.quantity, NEW.deleted_by_staff, NEW.id, 'wasted: order line cancelled');
    END IF;
  END LOOP;
  NEW.deleted_at := pg_catalog.now();
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_soft_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_soft_delete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_soft_delete BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN (OLD.is_deleted = false AND NEW.is_deleted = true) EXECUTE FUNCTION public.fn_reservation_order_soft_delete();

-- triggers/fn_reservation_recompute_discount.sql
CREATE FUNCTION public.fn_reservation_recompute_discount()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_biz bigint := COALESCE(NEW.id_business, OLD.id_business);
  v_res bigint := COALESCE(NEW.id_reservation, OLD.id_reservation);
  r public.reservation%ROWTYPE; dsc public.reservation_discount%ROWTYPE; v_final bigint;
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

CREATE TRIGGER trg_reservation_discount_recompute AFTER INSERT OR UPDATE OR DELETE ON public.reservation_discount
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_recompute_discount();

-- triggers/fn_reservation_recompute_paid.sql
CREATE FUNCTION public.fn_reservation_recompute_paid()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.type NOT IN ('payment', 'refund', 'write_off', 'debt') THEN
    RETURN NULL;
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  UPDATE public.reservation
     SET paid = COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction
                           WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
                             AND type IN ('payment', 'refund', 'write_off', 'debt')), 0),
         updated_at = pg_catalog.now()
   WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_recompute_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_recompute_paid() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_paid AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_recompute_paid();

-- triggers/fn_reservation_set_is_paid.sql
CREATE FUNCTION public.fn_reservation_set_is_paid()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_unpaid bigint := COALESCE(NEW.final_total, 0) - COALESCE(NEW.paid, 0);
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

CREATE TRIGGER trg_reservation_set_is_paid BEFORE INSERT OR UPDATE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_set_is_paid();

-- triggers/fn_reservation_transaction_fill_base.sql
CREATE FUNCTION public.fn_reservation_transaction_fill_base()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_pay_dec integer; v_base_dec integer; v_left bigint; v_owed bigint; o public.reservation_transaction%ROWTYPE;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  IF NEW.id_corrected_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_corrected_transaction;
    IF FOUND AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount THEN
      NEW.exchange_rate := o.exchange_rate;
      NEW.amount_in_base_currency := o.amount_in_base_currency;
      RETURN NEW;
    END IF;
  END IF;
  NEW.exchange_rate := public.fn_current_rate(NEW.id_business, NEW.id_currency);
  SELECT ci.decimal_places, cb.decimal_places INTO v_pay_dec, v_base_dec
    FROM public.currency ci JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base
   WHERE ci.id_business = NEW.id_business AND ci.id = NEW.id_currency;
  NEW.amount_in_base_currency := public.fn_to_base(NEW.amount, NEW.exchange_rate, v_pay_dec, v_base_dec);
  IF NEW.type = 'payment' THEN
    SELECT final_total - paid INTO v_left FROM public.reservation
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    IF NEW.amount_in_base_currency > v_left
       AND public.fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec) < v_left THEN
      NEW.amount_in_base_currency := v_left;
    END IF;
  ELSIF NEW.type = 'debt_payment' THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, NEW.id_reservation, NEW.id_business_customer);
    IF NEW.amount_in_base_currency > v_owed
       AND public.fn_to_base(NEW.amount - 1, NEW.exchange_rate, v_pay_dec, v_base_dec) < v_owed THEN
      NEW.amount_in_base_currency := v_owed;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_fill_base() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_fill_base BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NULL) EXECUTE FUNCTION public.fn_reservation_transaction_fill_base();

-- triggers/fn_reservation_transaction_overpay_debt.sql
CREATE FUNCTION public.fn_reservation_transaction_overpay_debt()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE; v_type public.reservation_transaction_type; v_res bigint; v_cust bigint;
        v_amt bigint; v_owed bigint;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_res := o.id_reservation; v_cust := o.id_business_customer; v_amt := -o.amount_in_base_currency;
  ELSE
    v_type := NEW.type; v_res := NEW.id_reservation; v_cust := NEW.id_business_customer; v_amt := NEW.amount_in_base_currency;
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

CREATE TRIGGER trg_reservation_transaction_overpay_debt BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_transaction_overpay_debt();

-- triggers/fn_reservation_transaction_reverse.sql
CREATE FUNCTION public.fn_reservation_transaction_reverse()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('payment %s not found', NEW.id_reversed_transaction), 'reservation_transaction', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'reservation_transaction', o.id);
  END IF;
  NEW.type := o.type; NEW.id_reservation := o.id_reservation; NEW.id_business_customer := o.id_business_customer;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.payment_method := o.payment_method;
  NEW.is_change := o.is_change; NEW.id_payment_transaction := o.id_payment_transaction; NEW.id_staff := o.id_staff;
  NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_reverse() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_reverse() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_reverse BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.id_reversed_transaction IS NOT NULL) EXECUTE FUNCTION public.fn_reservation_transaction_reverse();

-- triggers/fn_staff_admin_insert.sql
CREATE FUNCTION public.fn_staff_admin_insert()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = NEW.id_business) THEN
    PERFORM public.fn_raise('ADMIN_LOCKED', pg_catalog.format('business %s already has its owner', NEW.id_business), 'staff', NULL);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_staff_admin_insert() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_admin_insert() FROM PUBLIC;

CREATE TRIGGER trg_staff_admin_insert BEFORE INSERT ON public.staff
  FOR EACH ROW WHEN (NEW.is_admin) EXECUTE FUNCTION public.fn_staff_admin_insert();

-- triggers/fn_staff_admin_update.sql
CREATE FUNCTION public.fn_staff_admin_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.is_admin IS DISTINCT FROM OLD.is_admin
     OR NEW.is_active IS DISTINCT FROM OLD.is_active
     OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted THEN
    PERFORM public.fn_raise('ADMIN_LOCKED', pg_catalog.format('staff %s.%s: the owner row cannot change this way', NEW.id_business, NEW.id), 'staff', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_staff_admin_update() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_admin_update() FROM PUBLIC;

CREATE TRIGGER trg_staff_admin_update BEFORE UPDATE ON public.staff
  FOR EACH ROW WHEN (OLD.is_admin OR NEW.is_admin) EXECUTE FUNCTION public.fn_staff_admin_update();

-- triggers/fn_supplier_create_business_supplier_summary.sql
CREATE FUNCTION public.fn_supplier_create_business_supplier_summary()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.business_supplier_summary (id_business, id_supplier, id_currency)
  SELECT NEW.id_business, NEW.id, c.id FROM public.currency c WHERE c.id_business = NEW.id_business
  ON CONFLICT (id_business, id_supplier, id_currency) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_supplier_create_business_supplier_summary() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_supplier_create_business_supplier_summary() FROM PUBLIC;

CREATE TRIGGER trg_supplier_create_business_supplier_summary AFTER INSERT ON public.supplier
  FOR EACH ROW EXECUTE FUNCTION public.fn_supplier_create_business_supplier_summary();

-- triggers/fn_supplier_summary_recompute.sql
CREATE FUNCTION public.fn_supplier_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_due bigint; v_due_base bigint;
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

CREATE TRIGGER trg_invoice_supplier_summary AFTER UPDATE ON public.invoice
  FOR EACH ROW WHEN (OLD.final_total IS DISTINCT FROM NEW.final_total OR OLD.amount_paid IS DISTINCT FROM NEW.amount_paid)
  EXECUTE FUNCTION public.fn_supplier_summary_recompute();
