-- set_my_photo(p_choice text, p_path text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer chooses their picture (owner, 2026-11-27): Fasolya's own illustration ('default', every new
--            account starts with it), their own photo ('own': uploaded first to their own folder in the private bucket
--            'customer-photos', then named here), or none ('none': their initials). The app removes the old file after
--            this succeeds.
-- INPUTS:    p_choice 'default' | 'own' | 'none'; p_path the uploaded file ('<their id>/<random id>.webp') for 'own',
--            otherwise NULL
-- OUTPUT:    {"photo_choice": …, "photo_path": …}
-- TABLES:    customer (update), storage.objects (read: the file is there)
-- LOCKS:     the customer's own row (one UPDATE)
-- CHECKS:    a customer login (fn_customer_login: NO_PERMISSION, CUSTOMER_INACTIVE); a known choice, a path only with 'own'
--            and in the caller's own folder as a WebP (INVALID_VALUE); the file uploaded (PHOTO_NOT_UPLOADED); the table's
--            CHECKs hold the same (customer_photo_choice_check, customer_photo_path_check)
-- CALLED BY: customer app, Account ("Your photo"), through the cloud API
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE). Customer functions write no Log row (P10 list).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE, PHOTO_NOT_UPLOADED

CREATE FUNCTION public.set_my_photo(p_choice text, p_path text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  IF p_choice IS NULL OR p_choice NOT IN ('default', 'own', 'none') OR (p_choice = 'own') <> (p_path IS NOT NULL)
     OR (p_path IS NOT NULL AND p_path !~ ('^' || v_me::text || '/[0-9a-f-]{36}\.webp$')) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'default, own with a file in your own folder, or none', NULL, NULL);
  END IF;
  -- the file check only when a file is named: the statement is planned only then (a database without Supabase Storage,
  -- such as the local test one, still runs the other choices)
  IF p_path IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'customer-photos' AND o.name = p_path) THEN
      PERFORM public.fn_raise('PHOTO_NOT_UPLOADED', 'the photo has not arrived; upload it again', NULL, NULL);
    END IF;
  END IF;
  UPDATE public.customer SET photo_choice = p_choice, photo_path = p_path WHERE id = v_me;
  RETURN pg_catalog.jsonb_build_object('photo_choice', p_choice, 'photo_path', p_path);
END
$$;
ALTER FUNCTION public.set_my_photo(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_photo(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_photo(text, text) TO authenticated;
