// cloud/functions/payment-gateway/account.ts — reads a business's account with one provider, with its secret from the Vault
// (ONLINE PAYMENT GATEWAY RULE point 1). Used by payment-gateway and payment-sweep, the only two places that hold a secret;
// it is never sent anywhere but to that provider.
import type postgres from "npm:postgres@3.4.5";
import type { Account, ProviderName } from "./gateway.ts";

/** The business's account with this provider, or undefined when it has none (or its secret is gone from the Vault). */
export async function readAccount(sql: postgres.Sql, idBusiness: number, provider: ProviderName): Promise<Account | undefined> {
  const [r] = await sql`SELECT g.settings, g.is_test_mode, s.decrypted_secret AS secret
      FROM public.business_payment_gateway g JOIN vault.decrypted_secrets s ON s.id = g.secret_id
     WHERE g.id_business = ${idBusiness} AND g.provider = ${provider}`;
  return r ? { provider, settings: r.settings as Record<string, string>, secret: r.secret as string, testMode: r.is_test_mode !== false } : undefined;
}
