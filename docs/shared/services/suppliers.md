# Suppliers service (`shared/services/suppliers.ts`)

What it is for: what the Suppliers page needs from the database, as one interface (`SuppliersDb`).

- Reads: `supplier` (one supplier with what is due to them, for their own page), `invoicePage` (a supplier's invoices:
  list_supplier_invoices, filtered by overdue, not paid or paid, sorted, counted and paged by the database, with the totals bought,
  paid, owed and overdue), `page` (the Suppliers table: list_suppliers, 50 a page, sorted, searched and counted by the database, TABLE
  READ RULE; Invoices and You owe only for the money permissions) and `currencies` (the base currency and the ones in use, for the windows). Every invoice and payment shows in its own currency, also one the owner turned off later (`readCurrencies`, supabase/currencies.ts). Why: reading only the ones in use showed a $1,000 payment as 1,000 IQD once USD was turned off. Batch totals only through read_costs('batch', ids) (COST READ RULE: the cost columns are not readable from the
  table; a login without the right sees none, and the invoice still shows). The suppliers with what is due to each (business_supplier_summary, summed in the base currency), a supplier's
  invoices, one invoice with its discount, batches (product_finish on the invoice) and money rows (reversals marked),
  and the products kept in stock.
- Writes, only through the database functions: `addSupplier`/`updateSupplier` (create_supplier, update_supplier),
  `addInvoice` (create_invoice, with its due day or none), `setDueDate` (set_invoice_due_date), `receive` (receive_stock with source purchase: the total from the supplier's paper,
  never a unit cost: MINIMUM INPUT RULE), `addInvoiceWithStock` (create_invoice_with_stock) and `receiveLines`
  (receive_stock_lines): a supplier's whole paper in one go, each line a known product or a new one with its expiry and
  barcode, all or nothing (INVOICE LINES RULE, 0323; the New invoice and Receive stock windows use these two), `pay` (record_invoice_payment: payment, refund or write-off; a write-off sends
  no payment method), `cancelMoney` (cancel_invoice_transaction), `setDiscount`/`removeDiscount` (on the invoice only; `removeDiscount` takes a request key, 0251).
- `supabase/suppliers.ts`, tested on real rows in `supabase/suppliers.int.test.ts`: Riva's owner adds a supplier on the
  development database, receives stock on an invoice from the paper, pays, writes off the rounding, gives a discount and
  cancels, every check against the database's totals (OVERPAY, REFUND_TOO_BIG, PRODUCT_IS_PREPARED, a percent above 100, a
  request key counted once; NO DUMMY DATA RULE). Names and columns are checked
  against `sql/` by `supabase/contract.test.ts`.
