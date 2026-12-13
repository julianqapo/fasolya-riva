-- list_products_on_sale() RETURNS bigint[]
--
-- RUNS ON:   both
-- PURPOSE:   The products of the login's business that can be sold now: active, not removed, and no reason in
--            fn_sale_reasons (a price, a kitchen cost for one made here, stock for one bought). The Bill shows only these in
--            its menu (owner, 2026-12-13). Why a function: a waiter may not read kitchen costs (COST READ RULE), so the
--            Bill cannot tell by itself which dish has one; only ids come back, never a cost. Example: Ayran has no kitchen
--            cost; it is not in the list, so the waiter never taps it and gets COST_MISSING.
-- INPUTS:    none
-- OUTPUT:    the product ids, smallest first
-- TABLES:    product, product_price, product_prep (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login (fn_staff_login)
-- CALLED BY: staff app: Bill (shared/services/supabase/menu.ts, onSale)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN

CREATE FUNCTION public.list_products_on_sale()
RETURNS bigint[]
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  RETURN COALESCE((SELECT pg_catalog.array_agg(p.id ORDER BY p.id) FROM public.product p
                    WHERE p.id_business = l.o_id_business AND p.is_active AND NOT p.is_deleted
                      AND pg_catalog.cardinality(public.fn_sale_reasons(p.id_business, p.id)) = 0), '{}'::bigint[]);
END
$$;
ALTER FUNCTION public.list_products_on_sale() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_products_on_sale() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_products_on_sale() TO authenticated;
