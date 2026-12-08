-- 0255_close_debts_each_person_once
--
-- RUNS ON: both
-- WHAT:    fn_close_debts refuses the same debt request, or the same customer, twice in close_bill's p_debts with
--          INVALID_VALUE ("one part per person"), before it reads or saves anything.
-- WHY:     The check came after each part was saved, so a request's second debt hit the unique index
--          reservation_transaction_debt_request_key first: a raw error the screen showed as "Something went wrong"
--          (CLEAR ERRORS). Example: Sara confirmed 20,000 on her tab; a tablet sends her request twice; the cashier now
--          reads that one person is on the tab twice.
-- SAFE:    Only the function changes, same inputs and output; what was refused before is still refused, now with its code.
-- MATCHES: sql/rpc/fn_close_debts.sql; sql/RULES.md SEVERAL ON THE TAB RULE

-- rpc/fn_close_debts.sql
CREATE OR REPLACE FUNCTION public.fn_close_debts(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_id_base bigint,
  p_debts jsonb, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE e jsonb; v_id bigint; v_ids bigint[] := '{}'; v_out jsonb := '[]'::jsonb;
BEGIN
  -- each request and each customer once (close_bill checked every id is digits, so the casts cannot fail)
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) x
              GROUP BY x ? 'id_debt_request', COALESCE(x ->> 'id_debt_request', x ->> 'id_business_customer')::bigint
             HAVING pg_catalog.count(*) > 1) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the same person is on the tab twice: one part per person', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.business_customer b
   WHERE b.id_business = p_id_business
     AND (b.id IN (SELECT (x ->> 'id_business_customer')::bigint FROM pg_catalog.jsonb_array_elements(p_debts) x
                    WHERE x ? 'id_business_customer')
       OR b.id_customer IN (SELECT (public.fn_debt_request_read(p_id_business, p_id_reservation, (x ->> 'id_debt_request')::bigint)
                                    ->> 'id_customer')::uuid
                              FROM pg_catalog.jsonb_array_elements(p_debts) x WHERE x ? 'id_debt_request'))
   ORDER BY b.id FOR UPDATE;
  FOR e IN SELECT x FROM pg_catalog.jsonb_array_elements(p_debts) WITH ORDINALITY AS a(x, n) ORDER BY n LOOP
    v_id := public.fn_close_debt(p_id_business, p_id_staff, p_id_reservation, p_id_base, (e ->> 'id_business_customer')::bigint,
      (e ->> 'id_debt_request')::bigint, e ->> 'name', (e ->> 'amount')::numeric, p_note);
    IF v_id = ANY (v_ids) THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('customer %s is on the tab twice: one part per person', v_id), 'business_customer', v_id);
    END IF;
    v_ids := v_ids || v_id;
    v_out := v_out || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object('id_business_customer', v_id, 'amount', (e ->> 'amount')::numeric));
  END LOOP;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_close_debts(bigint, bigint, bigint, bigint, jsonb, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_close_debts(bigint, bigint, bigint, bigint, jsonb, text) FROM PUBLIC;
