-- get_business(p_organization_slug text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   What the customer app needs to open go.fasolya.com/<slug>: the business id, name, type, whether it is closed, and whether it
--            takes orders now (paid time left, SUBSCRIPTION RULE: false shows "not taking orders right now").
--            Never the owner's email.
-- INPUTS:    the slug
-- OUTPUT:    {id, name, type, is_closed, takes_orders} or NULL
-- TABLES:    business, business_type (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated;
