-- fn_bill_debts(p_id_business bigint, p_id_reservation bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): what the Close bill window shows about debts on customers with the app: who
--            sits at this bill (their seat and the nickname the other guests see: never a phone or an email, so staff can
--            pick the right person without collecting anyone's number), and every request asked on the bill that is still
--            open or was denied, with the customer's name and phone only once they confirmed. Why the phone then: the
--            business may need to call them about the debt; before, it is theirs alone.
-- INPUTS:    the business, the bill
-- OUTPUT:    {"people": [{"id_join", "nickname", "since"}], "requests": [{"id", "id_join", "nickname", "amount", "status",
--            "name", "phone", "asked_at", "answered_at"}]}; name and phone NULL unless confirmed
-- TABLES:    reservation, join_table, customer, debt_request (read)
-- LOCKS:     none (a read)
-- CHECKS:    the bill is this business's (NOT_FOUND)
-- CALLED BY: rpc/list_bill_debts.sql (staff, cloud mode), rpc/list_bill_debts_server.sql (a hybrid shop PC)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NOT_FOUND

CREATE FUNCTION public.fn_bill_debts(p_id_business bigint, p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'people', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_join', j.id, 'nickname', c.nickname, 'since', j.created_at)
                                                    ORDER BY j.created_at, j.id)
                          FROM public.join_table j LEFT JOIN public.customer c ON c.id = j.id_customer
                         WHERE j.id_business = p_id_business AND j.id_reservation = p_id_reservation AND NOT j.is_discharged), '[]'::jsonb),
    'requests', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_join', j.id, 'nickname', c.nickname,
                            'amount', d.amount, 'status', d.status,
                            'name', CASE WHEN d.status = 'confirmed' THEN d.name END,
                            'phone', CASE WHEN d.status = 'confirmed' THEN d.phone_number END,
                            'asked_at', d.created_at, 'answered_at', COALESCE(d.confirmed_at, d.ended_at)) ORDER BY d.created_at, d.id)
                          FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                          LEFT JOIN public.customer c ON c.id = j.id_customer
                         WHERE d.id_business = p_id_business AND j.id_reservation = p_id_reservation
                           AND d.status IN ('pending', 'confirmed', 'denied')), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.fn_bill_debts(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_debts(bigint, bigint) FROM PUBLIC;
