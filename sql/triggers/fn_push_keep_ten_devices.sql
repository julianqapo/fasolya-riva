-- fn_push_keep_ten_devices() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  PUSH RULE point 9 (0394): a person keeps at most 10 devices for notifications; one more takes the place of their
--           oldest. Why take the oldest and never refuse the new one: the new phone is the one in their hand, and the oldest is
--           usually gone already. Why 10: nobody carries more, while a script saving thousands would make every notification to
--           that person a flood. Example: Sara's eleventh phone in six years gets "Your order is ready"; her first, sold long
--           ago, is forgotten.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_customer_push_subscription_keep_ten AFTER INSERT OR UPDATE OF id_customer ON customer_push_subscription FOR EACH ROW
--           trg_staff_push_subscription_keep_ten AFTER INSERT OR UPDATE OF id_business, id_staff ON staff_push_subscription FOR EACH ROW
--           (an update: the same device saved again, or moved to this person)
-- TABLES:   customer, staff (locked), customer_push_subscription, staff_push_subscription (delete), only the row's own person's
-- LOCKS:    the person's row FOR NO KEY UPDATE, so two devices saved at the same moment count each other (that lock goes with the
--           one the row's foreign key already holds)
-- ERRORS:   none

CREATE FUNCTION public.fn_push_keep_ten_devices()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_TABLE_NAME = 'customer_push_subscription' THEN
    PERFORM 1 FROM public.customer WHERE id = NEW.id_customer FOR NO KEY UPDATE;
    DELETE FROM public.customer_push_subscription d
     WHERE d.id_customer = NEW.id_customer AND d.id <> NEW.id
       AND d.id NOT IN (SELECT k.id FROM public.customer_push_subscription k
                         WHERE k.id_customer = NEW.id_customer AND k.id <> NEW.id ORDER BY k.id DESC LIMIT 9);
  ELSE
    PERFORM 1 FROM public.staff WHERE id_business = NEW.id_business AND id = NEW.id_staff FOR NO KEY UPDATE;
    DELETE FROM public.staff_push_subscription d
     WHERE d.id_business = NEW.id_business AND d.id_staff = NEW.id_staff AND d.id <> NEW.id
       AND d.id NOT IN (SELECT k.id FROM public.staff_push_subscription k
                         WHERE k.id_business = NEW.id_business AND k.id_staff = NEW.id_staff AND k.id <> NEW.id ORDER BY k.id DESC LIMIT 9);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_push_keep_ten_devices() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_push_keep_ten_devices() FROM PUBLIC;
CREATE TRIGGER trg_customer_push_subscription_keep_ten AFTER INSERT OR UPDATE OF id_customer ON public.customer_push_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_push_keep_ten_devices();
CREATE TRIGGER trg_staff_push_subscription_keep_ten AFTER INSERT OR UPDATE OF id_business, id_staff ON public.staff_push_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_push_keep_ten_devices();
