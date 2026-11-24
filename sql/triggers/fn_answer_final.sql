-- fn_answer_final() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DATABASE IS THE GATE RULE: an answer is final. A chat request answered (accepted or declined) keeps its answer
--           (STATUS_ALREADY_CHANGED); a debt question answered (confirmed or denied) keeps its answer and its time
--           (DEBT_ALREADY_ANSWERED, DEBT CONFIRMATION RULE). answer_chat and answer_debt check first.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_customer_chat_answer_final BEFORE UPDATE ON customer_chat, trg_debt_confirmation_answer_final BEFORE
--           UPDATE ON debt_confirmation, FOR EACH ROW
-- TABLES:   none besides the row
-- LOCKS:    none (answer_chat and answer_debt lock the row first)
-- ERRORS:   STATUS_ALREADY_CHANGED, DEBT_ALREADY_ANSWERED.

CREATE FUNCTION public.fn_answer_final()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_TABLE_NAME = 'customer_chat' AND OLD.status::text <> 'requested'
     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.answered_at IS DISTINCT FROM OLD.answered_at) THEN
    PERFORM public.fn_raise('STATUS_ALREADY_CHANGED', pg_catalog.format('chat %s was already answered', NEW.id), 'customer_chat', NEW.id);
  END IF;
  IF TG_TABLE_NAME = 'debt_confirmation' AND OLD.status::text <> 'pending'
     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.answered_at IS DISTINCT FROM OLD.answered_at) THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', pg_catalog.format('debt question %s was already answered', NEW.id), 'debt_confirmation', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_answer_final() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_answer_final() FROM PUBLIC;
CREATE TRIGGER trg_customer_chat_answer_final BEFORE UPDATE ON public.customer_chat
  FOR EACH ROW EXECUTE FUNCTION public.fn_answer_final();
CREATE TRIGGER trg_debt_confirmation_answer_final BEFORE UPDATE ON public.debt_confirmation
  FOR EACH ROW EXECUTE FUNCTION public.fn_answer_final();
