-- fn_business_customer_block_delete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Refuses every hard DELETE on business_customer (SOFT-DELETE RULE): bills, payments and reports
--           point to these rows.
-- KIND:     GUARD
-- ATTACHED: trg_business_customer_block_delete BEFORE DELETE ON business_customer FOR EACH ROW
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   HARD_DELETE_BLOCKED.

CREATE FUNCTION public.fn_business_customer_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
    pg_catalog.format('business_customer %s.%s cannot be hard-deleted; set is_deleted instead', OLD.id_business, OLD.id), 'business_customer', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_customer_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_customer_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_business_customer_block_delete BEFORE DELETE ON public.business_customer
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_business_customer_block_delete();
