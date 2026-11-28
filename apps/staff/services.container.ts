// apps/staff/services.container.ts — the one place the staff app picks its service implementations (CLAUDE.md
// section 5). Switching a service = changing this file; no page changes.
import type { Services } from "@fasolya/services/services";
import { supabaseServices } from "@fasolya/services/supabase/services";

// The Supabase project comes from the environment, set when the files are built (CLAUDE.md section 2, Keys per
// environment): development and preview builds get the development project only (DEVELOPMENT DATABASE RULE).
// The app always runs on a real database (owner, 2026-11-27: "no more dummy data, use data from the database"); the
// pretend services in shared/services/mock/ are for the unit tests only.
// shortcut: always the cloud (SupabaseAdapter); the local server's address (<slug>.local.fasolya.com → LocalServerAdapter)
// is added with the local server (Build order, step 5)
export function createServices(): Services {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) throw new Error("No database set: copy apps/staff/.env.example to apps/staff/.env.local and fill in the development project");
  // the push key is public (it only lets the cloud's sender sign); without it, push shows as not available
  return supabaseServices(url, key, process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY);
}
