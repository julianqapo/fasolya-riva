-- 0125_bill_request_and_move
--
-- RUNS ON: both
-- WHAT:    (1) reservation.bill_requested_at: when someone asked for the bill ("Wants bill" on the Floor). The waiter sets
--              or clears it (new set_bill_request); a customer seated in the app asks through ask_for_bill (0126, cloud).
--              New trg_reservation_clear_bill_request clears it once the bill is paid in full or closed, sync pushes
--              included. Logins read the new column (a column grant does not cover new columns, COST READ RULE).
--          (2) fn_mirror_guard: on the cloud copy of a hybrid business, only ask_for_bill may change bill_requested_at
--              alone (it sets app.bill_request for its own transaction); everything else stays read-only.
--          (3) New move_bill: a table's open bill moves to another free table.
-- WHY:     Owner's decisions, 2026-11-27: the Floor as designed in parked/apple-design/ shows "Wants bill" and has Move;
--          the customer and the waiter both ask for the bill, and for a hybrid business the shop's copy wins over the
--          cloud's. Examples: table 3 asks for the bill and the Floor shows it waiting until the cashier takes the
--          money; guests at table 12 move inside to table 4 and their bill follows them with every dish.
-- SAFE:    A new nullable column (no default to fill, nothing to repair: SAFE CONSTRAINT RULE); new functions; the guard
--          only lets more through, for one field. A shop still on an older version never sends the column, so the cloud
--          keeps its own value until the shop updates.
-- MATCHES: sql/tables/reservation.sql; sql/triggers/fn_reservation_clear_bill_request.sql, fn_mirror_guard.sql;
--          sql/rpc/set_bill_request.sql, move_bill.sql

ALTER TABLE public.reservation ADD COLUMN bill_requested_at timestamptz NULL;
GRANT SELECT (bill_requested_at) ON public.reservation TO authenticated;

-- sql/triggers/fn_reservation_clear_bill_request.sql
CREATE FUNCTION public.fn_reservation_clear_bill_request()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- paid in full means something was ordered and all of it is settled; an empty bill keeps its request
  IF NEW.bill_requested_at IS NOT NULL AND (NEW.is_discharged OR (NEW.final_total > 0 AND NEW.paid >= NEW.final_total)) THEN
    NEW.bill_requested_at := NULL;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_clear_bill_request() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_clear_bill_request() FROM PUBLIC;
CREATE TRIGGER trg_reservation_clear_bill_request BEFORE UPDATE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_clear_bill_request();
ALTER TABLE public.reservation ENABLE ALWAYS TRIGGER trg_reservation_clear_bill_request;

-- sql/triggers/fn_mirror_guard.sql
CREATE OR REPLACE FUNCTION public.fn_mirror_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := CASE WHEN TG_OP = 'DELETE' THEN OLD.id_business ELSE NEW.id_business END;
BEGIN
  -- "not local" means cloud: hosted Supabase cannot set app.origin, so it is empty there (0031)
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND NOT (TG_TABLE_NAME = 'reservation' AND TG_OP = 'UPDATE' AND pg_catalog.current_setting('app.bill_request', true) = 'on'
              AND (pg_catalog.to_jsonb(NEW) - 'bill_requested_at') = (pg_catalog.to_jsonb(OLD) - 'bill_requested_at'))
     AND EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND sync_type = 'hybrid') THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY',
      pg_catalog.format('business %s is hybrid: its cloud copy is read-only, write to the local server', v_biz), TG_TABLE_NAME, NULL);
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END
$$;
ALTER FUNCTION public.fn_mirror_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_mirror_guard() FROM PUBLIC;

-- sql/rpc/set_bill_request.sql
CREATE FUNCTION public.set_bill_request(p_id_reservation bigint, p_requested boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_at timestamptz;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  IF p_requested IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'say whether the table asked for the bill', 'reservation', p_id_reservation); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation); END IF;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', p_id_reservation); END IF;
  UPDATE public.reservation
     SET bill_requested_at = CASE WHEN p_requested THEN COALESCE(bill_requested_at, pg_catalog.now()) END, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_reservation
  RETURNING bill_requested_at INTO v_at;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('bill_requested', p_requested), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_reservation, 'bill_requested_at', v_at);
END
$$;
ALTER FUNCTION public.set_bill_request(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_bill_request(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_bill_request(bigint, boolean) TO authenticated;

-- sql/rpc/move_bill.sql
CREATE FUNCTION public.move_bill(p_id_reservation bigint, p_id_place bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_place public.place%ROWTYPE; v_bill public.reservation%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  SELECT * INTO v_place FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('place %s not found', p_id_place), 'place', p_id_place); END IF;
  SELECT * INTO v_bill FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation); END IF;
  IF v_bill.is_discharged THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', p_id_reservation); END IF;
  IF v_bill.id_place IS NULL THEN
    PERFORM public.fn_raise('ORDER_TYPE_NOT_ALLOWED', 'only a bill at a table moves to another table', 'reservation', p_id_reservation);
  END IF;
  IF v_bill.id_place = p_id_place THEN   -- already there: a "Try again" after a lost reply
    RETURN pg_catalog.jsonb_build_object('id', p_id_reservation, 'id_place', p_id_place, 'moved', false);
  END IF;
  IF v_place.is_deleted OR v_place.status = 'not_available' THEN
    PERFORM public.fn_raise('PLACE_UNAVAILABLE', pg_catalog.format('place %s cannot be used', p_id_place), 'place', p_id_place);
  END IF;
  BEGIN
    UPDATE public.reservation SET id_place = p_id_place, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = p_id_reservation;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('PLACE_TAKEN', pg_catalog.format('place %s already has an open bill', p_id_place), 'place', p_id_place);
  END;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('id_place', p_id_place, 'from_place', v_bill.id_place), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_reservation, 'id_place', p_id_place, 'moved', true);
END
$$;
ALTER FUNCTION public.move_bill(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.move_bill(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.move_bill(bigint, bigint) TO authenticated;
