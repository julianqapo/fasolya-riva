-- fn_admin_businesses() RETURNS TABLE (...)
--
-- RUNS ON:   cloud only
-- PURPOSE:   The one definition of what the admin app shows about each business, so its list and its counts never
--            disagree (admin_list_businesses, admin_business_counts). One row per business, every business.
--            status: 'closed' (closed_at set); 'unpaid' (business.subscribed_until empty or past: the cloud refuses its new
--            orders, SUBSCRIPTION RULE point 3); 'free' (inside its free month); else 'paid'. Read from subscribed_until,
--            the same column the write gate reads, so "unpaid" here is exactly "refused" there.
--            last_activity_at: the newest Log row of the business (every change a person saves writes one, P10; a hybrid
--            shop PC's reach the cloud through sync). active = a Log row in the last 7 days and not closed.
--            Why the Log and not logins: a login proves someone opened the app, a Log row that work was saved. Example: a
--            café whose owner only looks at reports is not "working"; one that saved a bill yesterday is.
-- INPUTS:    none
-- OUTPUT:    id, name, organization_slug, email, business_type, sync_type, created_at, closed_at, subscribed_until, status,
--            is_active, last_activity_at, server_version, server_version_at, last_synced_at
-- TABLES:    business, business_type, business_subscription, log, business_sync (read)
-- LOCKS:     none (reads only)
-- CHECKS:    none: only admin functions call it, after fn_admin_login
-- CALLED BY: admin_list_businesses, admin_business_counts
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_admin_businesses()
RETURNS TABLE (id bigint, name text, organization_slug text, email text, business_type text, sync_type text,
               created_at timestamptz, closed_at timestamptz, subscribed_until timestamptz, status text, is_active boolean,
               last_activity_at timestamptz, server_version text, server_version_at timestamptz, last_synced_at timestamptz)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT b.id, b.name::text, b.organization_slug::text, b.email::text, t.name::text, b.sync_type::text, b.created_at, b.closed_at,
         b.subscribed_until,
         CASE WHEN b.closed_at IS NOT NULL THEN 'closed'
              WHEN b.subscribed_until IS NULL OR b.subscribed_until <= pg_catalog.now() THEN 'unpaid'
              WHEN EXISTS (SELECT 1 FROM public.business_subscription s
                            WHERE s.id_business = b.id AND s.payment_ref IS NULL AND s.reversed_at IS NULL
                              AND s.starts_at <= pg_catalog.now() AND s.expire_at > pg_catalog.now()) THEN 'free'
              ELSE 'paid' END,
         b.closed_at IS NULL AND COALESCE(a.at > pg_catalog.now() - interval '7 days', false),   -- no Log row at all: not active
         a.at, y.server_version::text, y.server_version_at, y.last_synced_at
    FROM public.business b
    JOIN public.business_type t ON t.id = b.id_business_type
    LEFT JOIN public.business_sync y ON y.id_business = b.id
    LEFT JOIN LATERAL (SELECT pg_catalog.max(l.created_at) AS at FROM public.log l WHERE l.id_business = b.id) a ON true
$$;
ALTER FUNCTION public.fn_admin_businesses() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_businesses() FROM PUBLIC;
