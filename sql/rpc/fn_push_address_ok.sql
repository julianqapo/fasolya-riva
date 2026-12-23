-- fn_push_address_ok(p_endpoint text) RETURNS boolean
--
-- RUNS ON:   cloud only (push is sent from the cloud: PUSH RULE)
-- PURPOSE:   PUSH RULE point 9 (0394): whether an address a device gives for its notifications belongs to a real push service:
--            Google (Chrome, Edge on Android, Samsung Internet, Opera), Mozilla (Firefox), Apple (Safari) or Windows (Edge). The
--            one place the list is written; a new service is added here only.
--            Why: the cloud sends to that address itself. Before, any web address was accepted, in any number: a customer could
--            save thousands of addresses of somebody else's site, and the sender posted to all of them at once and waited, while
--            other restaurants' "new order" notifications stood in line behind them.
-- INPUTS:    the address (PushSubscription.endpoint, given by the browser)
-- OUTPUT:    true only for https, one of those hosts exactly, and nothing before or after it but its path. So never
--            https://fcm.googleapis.com.evil.example/ or https://fcm.googleapis.com@evil.example/.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: save_push_subscription, save_push_subscription_server, admin_save_push_subscription; the CHECKs
--            <table>_address_check of the three push tables
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_push_address_ok(p_endpoint text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(p_endpoint ~ ('^https://(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.services\.mozilla\.com'
    || '|([a-z0-9-]+\.)*push\.apple\.com|([a-z0-9-]+\.)+notify\.windows\.com)(:443)?/'), false)
$$;
ALTER FUNCTION public.fn_push_address_ok(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_push_address_ok(text) FROM PUBLIC;
