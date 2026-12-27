// cloud/functions/payment-gateway/account.ts — reads a business's account with one provider, with its secret from the Vault
// (ONLINE PAYMENT GATEWAY RULE point 1), and the account a customer's try is paid into (point 2, 0370). Used by payment-gateway
// and payment-sweep, the only two places that hold a secret; it is never sent anywhere but to that provider.
import type { Db } from "./db.ts";
import type { Account, ProviderName } from "./gateway.ts";

/** The business's account with this provider now, or undefined when it has none (or its secret is gone from the Vault): for
 *  the owner's Settings only. A customer's try is started and asked about with its own account (readTryAccount). */
export async function readAccount(db: Db, idBusiness: number, provider: ProviderName): Promise<Account | undefined> {
  const [r] = await db.query(`SELECT g.settings, g.is_test_mode, s.decrypted_secret AS secret
      FROM public.business_payment_gateway g JOIN vault.decrypted_secrets s ON s.id = g.secret_id
     WHERE g.id_business = $1 AND g.provider = $2`, [idBusiness, provider]);
  return r ? { provider, settings: r.settings as Record<string, string>, secret: r.secret as string, testMode: r.is_test_mode !== false } : undefined;
}

/** The account a customer's try is paid into (0370): the copy the try kept when it was saved (customer_online_payment.gateway_*,
 *  trg_online_payment_account), whatever the owner saved since, with its own Vault secret, and `key`, that secret's id, which
 *  is the same for every try of one account. A try is started and asked about only with it. Undefined when the try is not
 *  found or its secret is gone from the Vault.
 *  Why: a try was asked about with the business's account as it is now, so a try paid into an account the owner replaced was
 *  looked for in the new one and never found. Example: Sara pays 30,000 at 20:25 into FastPay store "riva-old"; at 21:40 Riva
 *  saves "riva-new"; her try is still asked at riva-old. */
export async function readTryAccount(db: Db, idBusiness: number, id: number): Promise<{ account: Account; key: string; amount: number } | undefined> {
  const [r] = await db.query(`SELECT g.provider, p.gateway_settings AS settings, p.gateway_is_test_mode AS is_test_mode,
           p.gateway_secret_id AS secret_id, p.amount, s.decrypted_secret AS secret
      FROM public.customer_online_payment p
      JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
      JOIN vault.decrypted_secrets s ON s.id = p.gateway_secret_id
     WHERE p.id_business = $1 AND p.id = $2`, [idBusiness, id]);
  return r ? { account: { provider: r.provider as ProviderName, settings: r.settings as Record<string, string>, secret: r.secret as string,
    testMode: r.is_test_mode !== false }, key: String(r.secret_id), amount: Number(r.amount) } : undefined;
}

/** Whether two settings name the same account: the same keys with the same values, in any order (as jsonb compares them). */
export const sameSettings = (a: Record<string, string>, b: Record<string, string>) =>
  JSON.stringify(Object.entries(a).sort()) === JSON.stringify(Object.entries(b).sort());
