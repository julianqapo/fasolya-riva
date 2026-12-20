// apps/admin/services.container.ts — the one place the admin app picks its service implementations (CLAUDE.md section 5).
// Always the cloud: every admin function lives only on the cloud (ADMIN TABLE RULE), so there is no shop PC adapter.
import type { AdminServices } from "@fasolya/services/admin";
import { supabaseAdmin } from "@fasolya/services/supabase/admin";

// The Supabase project comes from the environment, set when the files are built (CLAUDE.md section 2, Keys per environment):
// development and preview builds get the development project only (DEVELOPMENT DATABASE RULE). No pretend service (NO DUMMY DATA RULE).
export function createServices(): AdminServices {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) throw new Error("No database set: put the development project's NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY in .env (the repo's top folder)");
  // the push key is public (it only lets the cloud's sender sign); without it, push shows as not available
  return supabaseAdmin(url, key, process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY);
}
