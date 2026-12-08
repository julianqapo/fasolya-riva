-- fn_close_debts(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_id_base bigint, p_debts jsonb,
--   p_note text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   SEVERAL ON THE TAB RULE (0253): the people at a table who each take part of the bill on their tab when it
--            closes. Locks every one of their business customers first, in id order, then saves each person's part through
--            fn_close_debt, in the order staff added them. Why first and in id order (LOCK BEFORE READ RULE): two tablets
--            closing two bills that name the same two customers would otherwise lock them in opposite orders and block each
--            other. Example: Ali and Omar sit at table 5; the bill closes with 40,000 on Ali's tab and 10,000 on Omar's.
-- INPUTS:    the business and staff (from the caller's login), the bill, the base currency; the list close_bill already
--            checked for its shape: [{"id_business_customer" or "id_debt_request" (with "name"), "amount"}]; the note
-- OUTPUT:    [{"id_business_customer", "amount"}], one per person
-- TABLES:    business_customer (lock), and those of fn_close_debt
-- LOCKS:     the caller holds the bill FOR UPDATE; the business customers named and those of the guests whose requests are
--            named, FOR UPDATE in id order (bill → customer)
-- CHECKS:    each person once (INVALID_VALUE): the same request or customer twice in the list is refused before anything is
--            read or saved (0255; why first: a request's second debt hit its unique index, a raw error the screen showed as
--            "Something went wrong"; example: Sara's confirmed 20,000 sent twice); the same customer reached two ways (a new
--            app customer's row made by an earlier part) after each part; and every check of fn_close_debt for each
-- CALLED BY: close_bill
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, and those of fn_close_debt

CREATE FUNCTION public.fn_close_debts(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_id_base bigint,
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
