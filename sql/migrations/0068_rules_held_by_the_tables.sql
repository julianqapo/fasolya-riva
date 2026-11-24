-- 0068_rules_held_by_the_tables
--
-- RUNS ON: both
-- WHAT:    DATABASE IS THE GATE RULE: ten rules that only the functions checked are now held by the tables themselves.
--          The functions still check first, so people keep the friendly codes.
--          - reservation_order (trg_reservation_order_guard): no new line on a closed bill except the kept part of a
--            returned line; a ready line on a closed bill stays ready (BILL_CLOSED); a new line needs an active product
--            (PRODUCT_UNAVAILABLE).
--          - business_customer: a customer who still owes is never removed (CHECK).
--          - reservation_transaction: a new debt only on an active customer (trigger, CUSTOMER_INACTIVE); a write-off, a
--            forgiven debt and a correction always carry a note (CHECK); change is cancelled only after its payment
--            (fn_reservation_transaction_reverse, CHANGE_LINKED).
--          - product_finish: no stock for a dish cooked to order (trigger, PRODUCT_IS_PREPARED).
--          - booking: only a pending booking changes; no cancel or no-show while its deposit bill is open (trigger).
--          - reservation / place: an open bill only on an available place (PLACE_UNAVAILABLE); a place with an open bill
--            is not closed or removed (PLACE_TAKEN).
--          - staff: usernames in lowercase; business: email in lowercase (CHECKs).
--          The CHECKs are NOT VALID (SAFE CONSTRAINT RULE): they hold for every new or changed row. The guard triggers
--          skip sync pushes like the cloud's other triggers: the local server's own copy already checked those rows.
-- WHY:     A function can be skipped or broken by the next change; a table rule cannot. Example: a future "move line"
--          function forgets the closed-bill check and adds a free dessert to last night's paid bill; or a bug saves a
--          username "Ali" next to "ali" and two staff share a login name. Now the tables refuse both.
-- MATCHES: sql/tables/business_customer.sql, reservation_transaction.sql, staff.sql, business.sql; sql/triggers/
--          fn_reservation_order_guard.sql, fn_reservation_transaction_debt_customer_active.sql,
--          fn_product_finish_not_prepared.sql, fn_booking_guard.sql, fn_reservation_place_available.sql,
--          fn_place_guard_open_bill.sql, fn_reservation_transaction_reverse.sql; sql/RULES.md DATABASE IS THE GATE RULE

ALTER TABLE public.business_customer ADD CONSTRAINT business_customer_removed_no_debt_check CHECK (NOT is_deleted OR debt = 0) NOT VALID;
ALTER TABLE public.reservation_transaction ADD CONSTRAINT reservation_transaction_note_check CHECK (
    (id_reversed_transaction IS NOT NULL OR type NOT IN ('write_off', 'debt_write_off') OR pg_catalog.btrim(COALESCE(note, '')) <> '')
    AND (id_corrected_transaction IS NULL OR pg_catalog.btrim(COALESCE(note, '')) <> '')) NOT VALID;
ALTER TABLE public.staff ADD CONSTRAINT staff_username_lower_check CHECK (username = pg_catalog.lower(username)) NOT VALID;
ALTER TABLE public.business ADD CONSTRAINT business_email_lower_check CHECK (email = pg_catalog.lower(email)) NOT VALID;

-- triggers/fn_reservation_order_guard.sql
CREATE FUNCTION public.fn_reservation_order_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closed boolean;
BEGIN
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  IF TG_OP = 'UPDATE' THEN
    IF v_closed AND OLD.is_done AND NOT NEW.is_done THEN
      PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed: its lines stay ready', NEW.id_reservation), 'reservation_order', NEW.id);
    END IF;
    RETURN NEW;
  END IF;
  -- the kept part of a line returned in this same action (return_items), on an open or a closed bill
  IF EXISTS (SELECT 1 FROM public.reservation_order o WHERE o.id_business = NEW.id_business AND o.id_reservation = NEW.id_reservation
               AND o.is_deleted AND o.deleted_at = pg_catalog.now() AND o.id_product = NEW.id_product AND o.price_sell = NEW.price_sell) THEN
    RETURN NEW;
  END IF;
  IF v_closed THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed', NEW.id_reservation), 'reservation_order', NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_active AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('PRODUCT_UNAVAILABLE', pg_catalog.format('product %s is not sold right now', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_guard() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_guard BEFORE INSERT OR UPDATE OF is_done ON public.reservation_order
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_reservation_order_guard();

-- triggers/fn_reservation_transaction_debt_customer_active.sql
CREATE FUNCTION public.fn_reservation_transaction_debt_customer_active()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.business_customer c WHERE c.id_business = NEW.id_business AND c.id = NEW.id_business_customer
                   AND c.is_active AND NOT c.is_deleted) THEN
    PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', NEW.id_business_customer),
      'business_customer', NEW.id_business_customer);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_customer_active() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_customer_active() FROM PUBLIC;
CREATE TRIGGER trg_reservation_transaction_debt_customer_active BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_customer_active();

-- triggers/fn_product_finish_not_prepared.sql
CREATE FUNCTION public.fn_product_finish_not_prepared()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_prepared) THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', pg_catalog.format('product %s is cooked to order and has no stock', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_not_prepared() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_not_prepared() FROM PUBLIC;
CREATE TRIGGER trg_product_finish_not_prepared BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_product_finish_not_prepared();

-- triggers/fn_booking_guard.sql
CREATE FUNCTION public.fn_booking_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.status <> 'pending' AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.booked_for IS DISTINCT FROM OLD.booked_for
       OR NEW.departure_at IS DISTINCT FROM OLD.departure_at OR NEW.id_place IS DISTINCT FROM OLD.id_place) THEN
    PERFORM public.fn_raise('BOOKING_NOT_PENDING', pg_catalog.format('booking %s is %s and cannot change', NEW.id, OLD.status), 'booking', NEW.id);
  END IF;
  IF NEW.status IN ('cancelled', 'no_show') AND OLD.status = 'pending' AND EXISTS (SELECT 1 FROM public.reservation r
       WHERE r.id_business = NEW.id_business AND r.id_booking = NEW.id AND NOT r.is_discharged) THEN
    PERFORM public.fn_raise('BOOKING_BILL_OPEN', pg_catalog.format('booking %s has an open deposit bill', NEW.id), 'booking', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_booking_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_booking_guard() FROM PUBLIC;
CREATE TRIGGER trg_booking_guard BEFORE UPDATE ON public.booking
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_booking_guard();

-- triggers/fn_reservation_place_available.sql
CREATE FUNCTION public.fn_reservation_place_available()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.place p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_place
                   AND p.status = 'available' AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('PLACE_UNAVAILABLE', pg_catalog.format('place %s is not available', NEW.id_place), 'place', NEW.id_place);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_place_available() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_place_available() FROM PUBLIC;
CREATE TRIGGER trg_reservation_place_available BEFORE INSERT OR UPDATE OF id_place ON public.reservation
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.id_place IS NOT NULL AND NOT NEW.is_discharged)
  EXECUTE FUNCTION public.fn_reservation_place_available();

-- triggers/fn_place_guard_open_bill.sql
CREATE FUNCTION public.fn_place_guard_open_bill()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = NEW.id_business AND r.id_place = NEW.id AND NOT r.is_discharged) THEN
    PERFORM public.fn_raise('PLACE_TAKEN', pg_catalog.format('place %s has an open bill', NEW.id), 'place', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_place_guard_open_bill() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_place_guard_open_bill() FROM PUBLIC;
CREATE TRIGGER trg_place_guard_open_bill BEFORE UPDATE OF status, is_deleted ON public.place
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.status = 'not_available' OR NEW.is_deleted)
                     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.is_deleted IS DISTINCT FROM OLD.is_deleted))
  EXECUTE FUNCTION public.fn_place_guard_open_bill();

-- triggers/fn_reservation_transaction_reverse.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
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
  -- CHANGE GIVEN BACK RULE in the table (DATABASE IS THE GATE RULE): change is cancelled only after its payment
  IF o.is_change AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = NEW.id_business
                                   AND x.id_reversed_transaction = o.id_payment_transaction) THEN
    PERFORM public.fn_raise('CHANGE_LINKED', pg_catalog.format('change %s is cancelled only with its payment', o.id), 'reservation_transaction', o.id);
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

