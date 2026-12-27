// shared/services/supabase/bought-product.int.ts — a bought product for the integration tests, made the one way a real
// business makes it (MENU MAKES PREPARED RULE, 0357; NO DUMMY DATA RULE): on a supplier's paper, with its first stock
// (receive_stock_lines). A test that needs the product with none in stock removes that first batch again
// (delete_unused_batch), so the product stays bought and the stock is 0. More stock of it comes on a new paper too
// (boughtMore): stock comes in only on a supplier's invoice (STOCK FROM AN INVOICE RULE, 0371).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Unit } from "../menu.ts";
import type { LocalText } from "../text.ts";
import { newRequestKey } from "../request-key.ts";
import { supabaseSuppliers } from "./suppliers.ts";
import { supabaseInventory } from "./inventory.ts";

const SUPPLIER = "Paper test supplier";

/** Makes `name` on a paper of the test supplier (made once per business, then reused) in the base currency. With `stock`,
 *  that batch stays; without, it is removed and the product has none. Returns the product and the batch kept, if any. */
export async function boughtProduct(client: SupabaseClient, idMenu: number, name: LocalText, unit: Unit,
  stock?: { quantity: number; total: number; expiry: string | null }): Promise<{ id: number; batch: number | null }> {
  const suppliers = supabaseSuppliers(client, () => {});
  const line = stock ?? { quantity: 1, total: 0, expiry: null };
  const invoice = await suppliers.addInvoiceWithStock(newRequestKey(), await testSupplier(suppliers), (await suppliers.currencies()).base.id, null,
    [{ product: { name, idMenu, unit }, quantity: line.quantity, total: line.total, expiry: line.expiry, barcode: null }]);
  const [made] = (await suppliers.invoice(invoice)).batches;
  if (stock) return { id: made.idProduct, batch: made.id };
  await supabaseInventory(client, () => {}).removeBatch(made.id);
  return { id: made.idProduct, batch: null };
}

/** More stock of a bought product, on a new paper of the test supplier in the base currency. Returns the batch and the paper. */
export async function boughtMore(client: SupabaseClient, idProduct: number, quantity: number, total: number,
  expiry: string | null = null): Promise<{ batch: number; invoice: number }> {
  const suppliers = supabaseSuppliers(client, () => {});
  const invoice = await suppliers.addInvoiceWithStock(newRequestKey(), await testSupplier(suppliers), (await suppliers.currencies()).base.id, null,
    [{ product: { id: idProduct }, quantity, total, expiry, barcode: null }]);
  const [made] = (await suppliers.invoice(invoice)).batches;
  return { batch: made.id, invoice };
}

/** The test supplier (made once per business, then reused). */
async function testSupplier(suppliers: ReturnType<typeof supabaseSuppliers>): Promise<number> {
  return (await suppliers.page({ search: SUPPLIER, sort: "name", descending: false, offset: 0 })).rows.find((s) => s.name === SUPPLIER)?.id
    ?? await suppliers.addSupplier(newRequestKey(), SUPPLIER, null);
}
