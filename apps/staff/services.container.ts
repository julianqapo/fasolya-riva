// apps/staff/services.container.ts — the one place the staff app picks its service implementations (CLAUDE.md
// section 5). Switching a service = changing this file; no page changes.
import type { AndroidBridge } from "@fasolya/services/android-push";
import type { Services } from "@fasolya/services/services";
import { supabaseServices } from "@fasolya/services/supabase/services";
import { isShopPcAddress } from "./app/local-address.ts";

// The Supabase project comes from the environment, set when the files are built (CLAUDE.md section 2, Keys per
// environment): development and preview builds get the development project only (DEVELOPMENT DATABASE RULE).
// The app and its tests always run on a real database (owner, 2026-11-27: "no more dummy data, use data from the
// database"; NO DUMMY DATA RULE): there is no pretend service.
// On a shop PC's own address (local-address.ts) the app talks to that PC: the shop PC answers the same paths as a Supabase
// project (shop-pc/server/src/tablets/server.ts), so the same adapter is pointed at the PC's address; that is the
// LocalServerAdapter of CLAUDE.md section 5. The push key too: the shop PC passes a tablet's sign-up on to the cloud for the
// staff member it checked (shop-pc/server/src/cloud/push.ts), and the cloud sends that tablet its notifications. Inside Fasolya's own Android
// app the notifications are the app's own instead (window.fasolyaApp; shared/services/android-push.ts).
export function createServices(): Services {
  if (typeof window !== "undefined" && isShopPcAddress(window.location.hostname)) {
    return supabaseServices(window.location.origin, "shop-pc", process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY,
      (window as { fasolyaApp?: AndroidBridge }).fasolyaApp);
  }
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) throw new Error("No database set: put the development project's NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY in .env (the repo's top folder)");
  // the push key is public (it only lets the cloud's sender sign); without it, push shows as not available
  return supabaseServices(url, key, process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY);
}
