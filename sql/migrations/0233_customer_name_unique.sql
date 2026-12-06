-- 0233_customer_name_unique
--
-- RUNS ON: both
-- WHAT:    Two customers of one business never share a name, capitals and spaces at the ends ignored (CUSTOMER NAME RULE):
--          the unique index business_customer_name_key on (id_business, lower(btrim(name))) for customers not removed,
--          and find_or_create_business_customer and update_business_customer refuse such a name first with
--          CUSTOMER_NAME_TAKEN (a phone already used still finds its customer, as before). A removed customer's name is
--          free again. No number or mark is ever added to a name: staff pick the customer from the list, or type the full
--          name (owner, 2026-12-05).
--          Before adding the index it checks the rows already saved and stops with a list of the customers that share a
--          name, so it never fails halfway (SAFE CONSTRAINT RULE: a unique index cannot be NOT VALID).
-- WHY:     With two "Omar", staff cannot tell whose debt is whose, and a close refused after a new customer was added left
--          a second "Omar" behind when the cashier tried again. Example: Omar owes 10,000; a waiter adds "omar" again for
--          a new debt; the debts are split over two people and nobody knows which Omar to ask. Now the second is refused,
--          and the cashier picks the Omar already in the list.
-- SAFE:    No shop runs the app yet, so the table rule comes with the functions' check (DATABASE IS THE GATE RULE point
--          5). Same inputs; an app on the version before gets CUSTOMER_NAME_TAKEN, which its screens show as unknown.
-- MATCHES: sql/tables/business_customer.sql, sql/rpc/find_or_create_business_customer.sql,
--          sql/rpc/update_business_customer.sql; sql/RULES.md CUSTOMER NAME RULE

DO $$
DECLARE v text;
BEGIN
  SELECT string_agg(pg_catalog.format('business %s: customers %s are all called %s', id_business, ids, n), '; ') INTO v
    FROM (SELECT id_business, pg_catalog.lower(pg_catalog.btrim(name)) n, string_agg(id::text, ', ' ORDER BY id) ids
            FROM public.business_customer WHERE NOT is_deleted GROUP BY 1, 2 HAVING count(*) > 1) x;
  IF v IS NOT NULL THEN RAISE EXCEPTION 'customers sharing a name must be renamed first (type their full names): %', v; END IF;
END $$;

CREATE UNIQUE INDEX business_customer_name_key ON public.business_customer (id_business, pg_catalog.lower(pg_catalog.btrim(name)))
  WHERE NOT is_deleted;

-- rpc/find_or_create_business_customer.sql
CREATE OR REPLACE FUNCTION public.find_or_create_business_customer(p_name text, p_phone_number text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', NULL, NULL);
  END IF;
  IF NULLIF(pg_catalog.btrim(p_phone_number), '') IS NOT NULL THEN
    SELECT id INTO v_id FROM public.business_customer
     WHERE id_business = l.o_id_business AND phone_number = pg_catalog.btrim(p_phone_number) AND NOT is_deleted;
    IF FOUND THEN RETURN pg_catalog.jsonb_build_object('id', v_id, 'found', true); END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND NOT is_deleted
               AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(p_name))) THEN
    PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: pick them, or type the full name', 'business_customer', NULL);
  END IF;
  INSERT INTO public.business_customer (id_business, name, phone_number)
  VALUES (l.o_id_business, pg_catalog.btrim(p_name), NULLIF(pg_catalog.btrim(p_phone_number), '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.find_or_create_business_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.find_or_create_business_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_or_create_business_customer(text, text) TO authenticated;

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
  IF COALESCE(p_is_deleted, false) AND (v_old ->> 'debt')::bigint > 0 THEN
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
