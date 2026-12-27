-- fn_reservation_transaction_refund_cap() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  MONEY BACK in the table (DATABASE IS THE GATE RULE, 0253, 0414): a bill never ends an action with more money
--           given back than really came in on it: its payments and refunds (change included) and what was paid back of its
--           debts, all in the base currency, stay at or above 0. Checked once at the end of the transaction (deferred, like
--           trg_reservation_check_balance) so valid corrections and cancellations of payments with change can swap rows, while
--           cancelling or lowering a debt_payment (or lowering a payment) after a refund is refused with REFUND_MORE_THAN_PAID.
--           Why: what is on a tab or was forgiven never came in, so it can never leave the drawer, and a debt payment already
--           refunded can never be undone to leave the bill below 0. Example: 100 on debt, +30 paid off debt, -30 refunded in
--           cash, then cancelling the +30 debt payment would leave 0 paid and 30 refunded (-30).
--           A change copy saved by a correction at today's rate (WRONG RATE CORRECTION RULE, 0274) is allowed when non-change
--           money in stays >= 0: it is cash already handed out at the mistyped rate, checked from the rows themselves.
--           A foreign-currency refund copy revalued at today's rate (0437) is likewise allowed when the currency and amount
--           match the reversed original, only the rate changed, and net money was >= 0 before that rate jump.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_refund_cap: CONSTRAINT TRIGGER AFTER INSERT ON reservation_transaction,
--           DEFERRABLE INITIALLY DEFERRED, FOR EACH ROW WHEN a payment, refund, debt_payment or overpayment row lowers net
--           money on the bill (amount_in_base_currency < 0; skips sync pushes: a shop on the old version must not stop its sync)
-- TABLES:   reservation_transaction (read: the bill's money rows, same business)
-- LOCKS:    none (every writer of a bill's money rows holds the bill FOR UPDATE)
-- ERRORS:   REFUND_MORE_THAN_PAID.

CREATE FUNCTION public.fn_reservation_transaction_refund_cap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_in numeric; v_in_no_change numeric; v_jump numeric;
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
    -- WRONG RATE CORRECTION RULE (0437): a foreign-currency refund saved at a mistyped rate whose real value at today's
    -- rate exceeds what came in on the bill (correct_transaction writes off the gap). Checked from the rows themselves:
    -- same currency and exact same native amount as the reversed original, only the rate changed, and net money was >= 0
    -- before all active same-amount refund rate jumps on this bill. Example: $38.17 refunded at 131 (counted 5,000) on a
    -- 15,000 bill; at 1,310 it is 50,002.7.
    IF NEW.type = 'refund' AND NOT NEW.is_change AND NEW.id_corrected_transaction IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.reservation_transaction o
       WHERE o.id_business = NEW.id_business AND o.id = NEW.id_corrected_transaction
         AND o.id_currency = NEW.id_currency AND o.amount = NEW.amount
         AND NEW.exchange_rate <> o.exchange_rate
         AND EXISTS (SELECT 1 FROM public.reservation_transaction rev
                      WHERE rev.id_business = o.id_business AND rev.id_reversed_transaction = o.id)
    ) THEN
      WITH RECURSIVE chain AS (
        SELECT x.id, x.id_corrected_transaction, x.id_currency, x.amount, x.amount_in_base_currency
          FROM public.reservation_transaction x
         WHERE x.id_business = NEW.id_business AND x.id_reservation = NEW.id_reservation
           AND x.type = 'refund' AND NOT x.is_change AND x.id_corrected_transaction IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction r2
                            WHERE r2.id_business = x.id_business AND r2.id_reversed_transaction = x.id)
        UNION ALL
        SELECT ox.id, ox.id_corrected_transaction, ox.id_currency, ox.amount, ox.amount_in_base_currency
          FROM chain c
          JOIN public.reservation_transaction ox ON ox.id_business = NEW.id_business AND ox.id = c.id_corrected_transaction
         WHERE ox.type = 'refund' AND NOT ox.is_change
           AND ox.id_currency = c.id_currency AND ox.amount = c.amount
           AND EXISTS (SELECT 1 FROM public.reservation_transaction r1
                        WHERE r1.id_business = ox.id_business AND r1.id_reversed_transaction = ox.id)
      )
      SELECT COALESCE(SUM(c.amount_in_base_currency - ox.amount_in_base_currency), 0) INTO v_jump
        FROM chain c
        JOIN public.reservation_transaction ox ON ox.id_business = NEW.id_business AND ox.id = c.id_corrected_transaction
       WHERE ox.type = 'refund' AND NOT ox.is_change
         AND ox.id_currency = c.id_currency AND ox.amount = c.amount
         AND EXISTS (SELECT 1 FROM public.reservation_transaction r1
                      WHERE r1.id_business = ox.id_business AND r1.id_reversed_transaction = ox.id);
      IF v_in - v_jump >= 0 THEN
        RETURN NULL;
      END IF;
    END IF;
    PERFORM public.fn_raise('REFUND_MORE_THAN_PAID', pg_catalog.format('bill %s: net money on this bill would be %s (below 0)',
      NEW.id_reservation, v_in), 'reservation', NEW.id_reservation);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_refund_cap() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_refund_cap() FROM PUBLIC;

CREATE CONSTRAINT TRIGGER trg_reservation_transaction_refund_cap AFTER INSERT ON public.reservation_transaction
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.type IN ('payment', 'refund', 'debt_payment', 'overpayment') AND NEW.amount_in_base_currency < 0)
  EXECUTE FUNCTION public.fn_reservation_transaction_refund_cap();
