-- list_my_debt_requests() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): the debts places ask this customer to confirm, not answered yet, for the
--            bell's cards: which place, how much, when. The customer answers with answer_debt_request.
-- INPUTS:    none
-- OUTPUT:    [{"id_business", "id", "business", "slug", "amount", "currency", "asked_at"}] (no decimals since 0244, MONEY IS A NUMBER RULE), oldest first
-- TABLES:    debt_request, join_table, business, currency (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login; only their own requests made since their account started (ONE LOGIN TWO APPS RULE point 4)
-- CALLED BY: the customer app's bell (apps/customer/app/alerts.logic.ts)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE

CREATE FUNCTION public.list_my_debt_requests()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid := public.fn_customer_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', d.id_business, 'id', d.id, 'business', b.name,
                     'slug', b.organization_slug, 'amount', d.amount, 'currency', cu.code, 'asked_at', d.created_at)
                     ORDER BY d.created_at, d.id)
                     FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                     JOIN public.business b ON b.id = d.id_business
                     JOIN public.currency cu ON cu.id_business = d.id_business AND cu.is_base
                    WHERE j.id_customer = v_me AND d.status = 'pending' AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_debt_requests() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debt_requests() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debt_requests() TO authenticated;
