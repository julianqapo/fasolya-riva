-- 0419_exchange_rate_upper_bound
--
-- RUNS ON: both
-- WHAT:    set_exchange_rate enforces an upper bound of 1,000,000,000,000 (10^12) on p_rate (NUMBER_TOO_BIG).
-- WHY:     Previously, p_rate >= 10^15 in 'base_per_unit' bypassed validation and crashed with an unhandled PostgreSQL
--          numeric_value_out_of_range (22003) error on exchange_rate.rate NUMERIC(30,15). Capping at 10^12 still allows
--          extreme weak-currency ratios (e.g. 10^9) while preventing raw numeric overflow.
-- SAFE:    Replaces set_exchange_rate with the same signature; no table columns or saved rows change.
-- MATCHES: sql/rpc/set_exchange_rate.sql

-- rpc/set_exchange_rate.sql
CREATE OR REPLACE FUNCTION public.set_exchange_rate(p_id_currency bigint, p_rate numeric, p_direction text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_base bigint; v_rate numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND NOT is_base;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'a currency other than the base is needed', 'currency', p_id_currency); END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_rate IS NULL OR NOT (p_rate > 0 AND p_rate < 'Infinity') OR p_direction NOT IN ('base_per_unit', 'units_per_base') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a rate above 0, typed as base_per_unit or units_per_base', 'currency', p_id_currency);
  END IF;
  -- NUMBER LIMIT RULE (0419): refuse extreme rates cleanly before NUMERIC(30,15) overflows with raw 22003
  IF p_rate > 1000000000000 THEN
    PERFORM public.fn_raise('NUMBER_TOO_BIG', 'this rate is too large to save', 'currency', p_id_currency);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_rate := CASE p_direction WHEN 'base_per_unit' THEN p_rate ELSE pg_catalog.round(1 / p_rate, 15) END;
  IF v_rate <= 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'this rate is too small to save', 'currency', p_id_currency); END IF;
  PERFORM 1 FROM public.exchange_rate WHERE id_business = l.o_id_business AND id_currency_from = p_id_currency AND id_currency_to = v_base FOR UPDATE;
  INSERT INTO public.exchange_rate (id_business, id_currency_from, id_currency_to, rate, updated_by_staff, updated_at)
  VALUES (l.o_id_business, p_id_currency, v_base, v_rate, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business, id_currency_from, id_currency_to)
  DO UPDATE SET rate = EXCLUDED.rate, updated_by_staff = EXCLUDED.updated_by_staff, updated_at = EXCLUDED.updated_at
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'exchange_rate', v_id, 'update', pg_catalog.jsonb_build_object('id_currency', p_id_currency, 'rate', v_rate), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_exchange_rate(bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_exchange_rate(bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_exchange_rate(bigint, numeric, text) TO authenticated;
