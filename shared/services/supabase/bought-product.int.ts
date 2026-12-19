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
  const invoice = await paper(client);
  const line = stock ?? { quantity: 1, total: 0, expiry: null };
  const [made] = await suppliers.receiveLines(newRequestKey(), invoice, [{ product: { name, idMenu, unit }, quantity: line.quantity,
    total: line.total, expiry: line.expiry, barcode: null }]);
  if (stock) return { id: made.idProduct, batch: made.idProductFinish };
  await supabaseInventory(client, () => {}).removeBatch(made.idProductFinish);
  return { id: made.idProduct, batch: null };
}

/** More stock of a bought product, on a new paper of the test supplier in the base currency. Returns the batch and the paper. */
export async function boughtMore(client: SupabaseClient, idProduct: number, quantity: number, total: number,
  expiry: string | null = null): Promise<{ batch: number; invoice: number }> {
  const invoice = await paper(client);
  const [made] = await supabaseSuppliers(client, () => {}).receiveLines(newRequestKey(), invoice,
    [{ product: { id: idProduct }, quantity, total, expiry, barcode: null }]);
  return { batch: made.idProductFinish, invoice };
}

/** A new paper of the test supplier (made once per business, then reused), in the base currency. */
async function paper(client: SupabaseClient): Promise<number> {
  const suppliers = supabaseSuppliers(client, () => {});
  const idSupplier = (await suppliers.load()).suppliers.find((s) => s.name === SUPPLIER)?.id
    ?? await suppliers.addSupplier(newRequestKey(), SUPPLIER, null);
  return suppliers.addInvoice(newRequestKey(), idSupplier, (await suppliers.currencies()).base.id);
}
