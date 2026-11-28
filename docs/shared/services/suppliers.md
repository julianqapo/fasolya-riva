# Suppliers service (`shared/services/suppliers.ts`)

What it is for: what the Suppliers page needs from the database, as one interface (`SuppliersDb`).

- Reads: `page` (the Suppliers table: list_suppliers, 50 a page, sorted, searched and counted by the database, TABLE
  READ RULE; Invoices and You owe only for the money permissions; `supplierPage` gives the same pages for the pretend
  service and its tests) and `currencies` (the base currency and the ones in use, for the windows). Batch totals only through read_costs('batch', ids) (COST READ RULE: the cost columns are not readable from the
  table; a login without the right sees none, and the invoice still shows). The suppliers with what is due to each (business_supplier_summary, summed in the base currency), a supplier's
  invoices, one invoice with its discount, batches (product_finish on the invoice) and money rows (reversals marked),
  and the products kept in stock.
- Writes, only through the database functions: `addSupplier`/`updateSupplier` (create_supplier, update_supplier),
  `addInvoice` (create_invoice), `receive` (receive_stock with source purchase: the total from the supplier's paper,
  never a unit cost: MINIMUM INPUT RULE), `pay` (record_invoice_payment: payment, refund or write-off; a write-off sends
  no payment method), `cancelMoney` (cancel_invoice_transaction), `setDiscount`/`removeDiscount` (on the invoice only).
- `supabase/suppliers.ts` (tested with a fake client), `mock/suppliers.ts` (the database's checks and codes: OVERPAY,
  REFUND_TOO_BIG, PRODUCT_IS_PREPARED, a whole percent, a request key counted once; tested). Names and columns are checked
  against `sql/` by `supabase/contract.test.ts`.
