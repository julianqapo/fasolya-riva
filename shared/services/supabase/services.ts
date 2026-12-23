// shared/services/supabase/services.ts — every service of the staff app on the cloud (Supabase), built from the
// project's address and its public key (both from the environment: DEVELOPMENT DATABASE RULE). Two clients: one for
// the owner's email login (Supabase Auth), and one for every read and write, which sends whichever login this device
// holds: the staff login from the signing function, else the owner's.
import { createClient } from "@supabase/supabase-js";
import type { Services } from "../db.ts";
import { claimsOf, supabaseAuth } from "./auth.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";
import { supabaseMenu } from "./menu.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseCustomers } from "./customers.ts";
import { supabaseSuppliers } from "./suppliers.ts";
import { supabaseInventory } from "./inventory.ts";
import { supabaseExpenses } from "./expenses.ts";
import { supabaseStaff } from "./staff.ts";
import { supabaseSettings } from "./settings.ts";
import { supabaseReports } from "./reports.ts";
import { supabaseInsights } from "./insights.ts";
import { supabaseLogs } from "./logs.ts";
import { supabasePrinters } from "./printers.ts";
import { supabaseBookings } from "./bookings.ts";
import { supabaseCorrections } from "./corrections.ts";
import { supabaseHistory } from "./history.ts";
import { supabaseShopPc } from "./shop-pc.ts";
import { browserStaffToken } from "./staff-token.ts";
import { deviceLogin } from "./device-login.ts";
import { DbError, withTimeout } from "../errors.ts";
import { supabasePush } from "./push.ts";
import { androidPush, type AndroidBridge } from "../android-push.ts";

/** `pushKey`: the VAPID public key the push sender signs with (public; from the environment), or none: then push shows as
 *  not available on this device. `android`: Fasolya's Android app this page is shown in, which rings by itself (android-push.ts). */
export function supabaseServices(url: string, publishableKey: string, pushKey?: string, android?: AndroidBridge): Services {
  const authClient = createClient(url, publishableKey, { auth: { persistSession: true, autoRefreshToken: true } });
  const staffToken = browserStaffToken();
  // an owner's login that could not be renewed is OFFLINE (deviceLogin), never a request sent with no login at all: its
  // refusal would sign the owner out
  const token = async () => staffToken.get()?.token ?? (await deviceLogin(authClient))?.access_token ?? null;
  const dataClient = createClient(url, publishableKey, { accessToken: token });
  const auth = supabaseAuth(authClient, dataClient, staffToken, `${url}/functions/v1`, publishableKey);
  // a login the database no longer accepts: sign out here too, so the app goes to the login page
  const loginGone = () => { void auth.signOut(); };
  // on a shop PC's address the PC itself answers a few things the cloud cannot (its "publishable key" is the word "shop-pc"),
  // with the same login. Why: an owner signed in with their email (cloud mode) sent it none, and was signed out
  const shopPc = publishableKey === "shop-pc" ? { base: url, token } : undefined;
  const staff = supabaseStaff(dataClient, loginGone);
  // whom app orders ring for: whoever may answer them (PUSH RULE point 6). Plain reads, never a refused call: each of those is a row in
  // the developer's log, and this is asked on every page
  const mayHear = async () => {
    if (!(await withTimeout(staff.holds(Number(claimsOf(staffToken.get()?.token)?.id_staff), "online_orders")))) throw new DbError("NO_PERMISSION");
  };
  const push = android ? androidPush(android, () => staffToken.get()?.token ?? null, mayHear) : supabasePush(dataClient, "staff", pushKey);
  return { auth, push, db: { onlineOrders: supabaseOnlineOrders(dataClient, loginGone, shopPc),
    menu: supabaseMenu(dataClient, loginGone, !!shopPc),
    bills: supabaseBills(dataClient, loginGone), customers: supabaseCustomers(dataClient, loginGone),
    suppliers: supabaseSuppliers(dataClient, loginGone), inventory: supabaseInventory(dataClient, loginGone),
    expenses: supabaseExpenses(dataClient, loginGone), staff,
    settings: supabaseSettings(dataClient, loginGone, shopPc ? undefined : { url: `${url}/functions/v1`, key: publishableKey, token }), reports: supabaseReports(dataClient, loginGone),
    insights: supabaseInsights(dataClient, loginGone),
    logs: supabaseLogs(dataClient, loginGone),
    // the printers this PC reaches, and the app orders cancelled after they went on a bill here
    printers: supabasePrinters(dataClient, loginGone, shopPc),
    bookings: supabaseBookings(dataClient, loginGone), corrections: supabaseCorrections(dataClient, loginGone),
    history: supabaseHistory(dataClient, loginGone),
    shopPc: supabaseShopPc(dataClient, url, loginGone, shopPc) } };
}
