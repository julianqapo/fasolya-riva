-- 0105_one_place_at_a_time
--
-- RUNS ON: cloud
-- WHAT:    ONE PLACE RULE: a customer has at most one open join anywhere. join_reservation locks the customer's own row
--          before the bill, so two scans by one account at the same moment run one after the other and the second ends
--          the first's join (LEAVING RULE). The table holds it too: UNIQUE (id_customer) WHERE NOT is_discharged
--          (DATABASE IS THE GATE RULE). Before the rule is added, every extra open join a customer already has is ended
--          through fn_discharge_join_row (the newest stays), exactly as if they had left.
-- WHY:     Audit round 10, finding 2 (owner's decision, 2026-11-24). The one-open-join rule was per business, and
--          join_reservation only ended the joins it could already see. Example: Sara scans Riva's table 5 on her phone
--          and Adam's table 2 on her tablet in the same second; both stayed open, and she could order at both.
--          join_table is cloud only and never synced, so the table rule comes in this same update (SAFE CONSTRAINT RULE).
-- MATCHES: sql/rpc/join_reservation.sql, sql/tables/join_table.sql; sql/RULES.md ONE PLACE RULE, LOCK BEFORE READ RULE

-- rpc/join_reservation.sql
CREATE OR REPLACE FUNCTION public.join_reservation(p_id_business bigint, p_id_reservation bigint, p_join_token uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- ONE PLACE RULE (0105): the account's own row first, so a second scan at another business waits and then sees this join
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation AND join_token = p_join_token
     AND NOT is_discharged FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'This table is not open yet, or the code is wrong. Ask the waiter, or try again in a moment.', 'reservation', NULL);
  END IF;
  SELECT id INTO v_id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation
     AND id_customer = v_me AND NOT is_discharged;
  IF v_id IS NOT NULL THEN RETURN pg_catalog.jsonb_build_object('id_join_table', v_id, 'id_reservation', p_id_reservation); END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged ORDER BY id_business, id LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  INSERT INTO public.join_table (id_business, id_customer, id_reservation) VALUES (p_id_business, v_me, p_id_reservation) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id_join_table', v_id, 'id_reservation', p_id_reservation);
END
$$;
ALTER FUNCTION public.join_reservation(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.join_reservation(bigint, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.join_reservation(bigint, bigint, uuid) TO authenticated;

-- repair first: every open join but each customer's newest ends, with the LEAVING RULE's clean-up
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT id_business, id FROM (
             SELECT id_business, id, pg_catalog.row_number() OVER (PARTITION BY id_customer ORDER BY created_at DESC, id_business DESC, id DESC) AS n
               FROM public.join_table WHERE NOT is_discharged) x
            WHERE n > 1 LOOP
    PERFORM public.fn_discharge_join_row(r.id_business, r.id);
  END LOOP;
END
$$;
CREATE UNIQUE INDEX join_table_one_place_idx ON public.join_table (id_customer) WHERE NOT is_discharged;
