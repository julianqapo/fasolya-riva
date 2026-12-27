-- 0440_remove_dead_legacy_rpcs_cloud
--
-- RUNS ON: cloud
-- WHAT:    Updates set_online_payment_ref error wording from ZainCash-specific to provider-neutral,
--          drops the legacy storage read policy products_read_menu (superseded by public bucket 'products' in 0224),
--          and drops the four dead cloud-only legacy functions: read_bill_joins, find_or_create_app_business_customer,
--          fn_menu_photo, and get_sync_checksum.
-- WHY:     None of these functions or policies have any runtime caller in HEAD or any released version (v1.0.0–v1.0.4):
--          DEBT CONFIRMED FIRST RULE (0235/0236) replaced read_bill_joins and find_or_create_app_business_customer,
--          the public 'products' bucket (0224) replaced fn_menu_photo / products_read_menu, and the daily/barrier row-count
--          comparison was retired on 2026-12-19 (owner, 2026-12-27; REMOVE UNUSED LEGACY CODE).
-- SAFE:    Only removes unused legacy RPCs and a redundant anon storage policy on an already-public bucket;
--          updates two error text strings in set_online_payment_ref while keeping its codes and signature unchanged.
-- MATCHES: sql/rpc/set_online_payment_ref.sql; sql/rpc/read_bill_debts.sql; sql/rpc/download_rows.sql;
--          sql/tables/join_table.sql; sql/INDEX.md; sql/RULES.md

-- sql/rpc/set_online_payment_ref.sql
CREATE OR REPLACE FUNCTION public.set_online_payment_ref(p_id_business bigint, p_id bigint, p_ref text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record;
BEGIN
  IF p_ref IS NULL OR pg_catalog.char_length(p_ref) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the provider''s id is 1 to 100 characters', 'customer_online_payment', p_id);
  END IF;
  -- business lock first (0435): matches finish_online_payment (0407), bill writers and switch_step
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT status, provider_ref, created_at, id_reservation INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' OR p.provider_ref IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this try already has the provider''s id or is finished', 'customer_online_payment', p_id);
  END IF;
  -- the bill, after the try (0361): the table's guard counts its money under this lock
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p.id_reservation FOR UPDATE;
  IF NOT public.fn_online_payment_holds(NULL, p.created_at) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET provider_ref = p_ref, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
END
$$;
ALTER FUNCTION public.set_online_payment_ref(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) TO fasolya_payments;

DO $$
BEGIN
  IF pg_catalog.to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'DROP POLICY IF EXISTS products_read_menu ON storage.objects';
  END IF;
END
$$;

DROP FUNCTION IF EXISTS public.read_bill_joins(bigint);
DROP FUNCTION IF EXISTS public.find_or_create_app_business_customer(bigint, text);
DROP FUNCTION IF EXISTS public.fn_menu_photo(text);
DROP FUNCTION IF EXISTS public.get_sync_checksum(text, text[]);
