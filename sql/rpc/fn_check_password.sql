-- fn_check_password(p_password text) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   STAFF PASSWORD RULE: refuses a new staff or owner POS password that is too weak, before it is hashed.
--            One place, so add_staff and update_staff (and set_owner_pos_login through it) can never differ.
-- INPUTS:    the new password as typed
-- OUTPUT:    nothing; raises when the password is weak
-- TABLES:    none
-- LOCKS:     none (reads nothing)
-- CHECKS:    8 characters or more; at most 72 bytes (bcrypt ignores the rest); at least one letter in any language,
--            one number and one special character (WEAK_PASSWORD)
-- CALLED BY: add_staff, update_staff
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    WEAK_PASSWORD
--
-- Character classes, written by code point so they are the same on every server whatever its language setting:
--   number   0-9, Arabic-Indic ٠-٩ and Persian / Kurdish ۰-۹ digits
--   special  the ASCII symbols ! " # $ % & ' ( ) * + , - . / : ; < = > ? @ [ \ ] ^ _ ` { | } ~ and the Arabic
--            ، ؛ ؟ ٪ ٫ ٬ ۔ (what Arabic keyboards type)
--   letter   any other character that is not a space or a control character, so Arabic, Kurdish, Syriac and
--            English letters all count.

CREATE FUNCTION public.fn_check_password(p_password text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF p_password IS NULL OR pg_catalog.char_length(p_password) < 8 OR pg_catalog.octet_length(p_password) > 72
     OR p_password !~ '[0-9٠-٩۰-۹]'
     OR p_password !~ '[!-/:-@[-`{-~،؛؟٪٫٬۔]'
     OR p_password !~ '[^[:space:][:cntrl:]0-9٠-٩۰-۹!-/:-@[-`{-~،؛؟٪٫٬۔]' THEN
    PERFORM public.fn_raise('WEAK_PASSWORD',
      'a password has 8 characters or more (at most 72 bytes), with a letter, a number and a special character', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_check_password(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_check_password(text) FROM PUBLIC;
