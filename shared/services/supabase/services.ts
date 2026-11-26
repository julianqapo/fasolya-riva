// shared/services/supabase/services.ts — every service of the staff app on the cloud (Supabase), built from the
// project's address and its public key (both from the environment: DEVELOPMENT DATABASE RULE).
import { createClient } from "@supabase/supabase-js";
import type { Services } from "../db.ts";
import { supabaseAuth } from "./auth.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";

export function supabaseServices(url: string, publishableKey: string): Services {
  const client = createClient(url, publishableKey, { auth: { persistSession: true, autoRefreshToken: true } });
  const auth = supabaseAuth(client);
  // a login the database no longer accepts: sign out here too, so the app goes to the login page
  const loginGone = () => { void auth.signOut(); };
  return { auth, db: { onlineOrders: supabaseOnlineOrders(client, loginGone) } };
}
