-- 0014_trigger_functions_security_definer
--
-- RUNS ON: both
-- WHAT:    Every trigger function now runs with its owner's rights (SECURITY DEFINER, owner fasolya_api).
-- WHY:     A deferred trigger (trg_reservation_check_balance) runs at COMMIT, after the function that
--          caused it has returned, so it ran with the login's rights and could not even raise its own
--          error. The design notes already say triggers run with security definer privileges
--          (RLS section, Trigger Bypass). Found by sql_test/10_bill_flow.sql.
-- MATCHES: sql/triggers/<name>.sql for each function below.

ALTER FUNCTION public.fn_add_take_money_fill_base() SECURITY DEFINER;
ALTER FUNCTION public.fn_add_take_money_reverse() SECURITY DEFINER;
ALTER FUNCTION public.fn_block_on_lockdown() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_create_invoice_counter() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_create_owner_staff() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_create_sync_state() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_customer_block_delete() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_customer_debt() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_lock_type() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_summary_no_negative_balance() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_summary_no_negative_tips() SECURITY DEFINER;
ALTER FUNCTION public.fn_business_summary_recompute() SECURITY DEFINER;
ALTER FUNCTION public.fn_currency_base_only_at_signup() SECURITY DEFINER;
ALTER FUNCTION public.fn_currency_create_summaries() SECURITY DEFINER;
ALTER FUNCTION public.fn_currency_guard_delete() SECURITY DEFINER;
ALTER FUNCTION public.fn_currency_lock_base() SECURITY DEFINER;
ALTER FUNCTION public.fn_currency_lock_fields() SECURITY DEFINER;
ALTER FUNCTION public.fn_exchange_rate_history() SECURITY DEFINER;
ALTER FUNCTION public.fn_expenditure_fill_base() SECURITY DEFINER;
ALTER FUNCTION public.fn_expenditure_reverse() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_apply_stock() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_assign_number() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_lock_fields() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_recompute_amount_paid() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_recompute_final_total() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_set_is_paid() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_transaction_fill_base() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_transaction_overpay() SECURITY DEFINER;
ALTER FUNCTION public.fn_invoice_transaction_reverse() SECURITY DEFINER;
ALTER FUNCTION public.fn_order_status_update_cache() SECURITY DEFINER;
ALTER FUNCTION public.fn_order_status_validate_transition() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_apply_item_left() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_finish_apply_movement() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_finish_block_delete() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_finish_init_item_left() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_finish_lock_fields() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_finish_movement_reverse() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_finish_set_cost_base() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_img_cap() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_lock_fields() SECURITY DEFINER;
ALTER FUNCTION public.fn_product_price_history() SECURITY DEFINER;
ALTER FUNCTION public.fn_raise_immutable() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_apply_line() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_block_delete() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_block_orphan_children() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_check_balance() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_order_block_delete() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_order_block_undelete() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_order_lock_fields() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_order_soft_delete() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_recompute_discount() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_recompute_paid() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_set_is_paid() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_transaction_fill_base() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_transaction_overpay_debt() SECURITY DEFINER;
ALTER FUNCTION public.fn_reservation_transaction_reverse() SECURITY DEFINER;
ALTER FUNCTION public.fn_staff_admin_insert() SECURITY DEFINER;
ALTER FUNCTION public.fn_staff_admin_update() SECURITY DEFINER;
ALTER FUNCTION public.fn_supplier_create_business_supplier_summary() SECURITY DEFINER;
ALTER FUNCTION public.fn_supplier_summary_recompute() SECURITY DEFINER;
