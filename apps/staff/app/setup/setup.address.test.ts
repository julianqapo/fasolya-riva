// apps/staff/app/setup/setup.address.test.ts — the address the shop PC's setup page shows staff, with its QR code, follows the
// internet: the https name while it can be found, the PC's number on the Wi-Fi while emergency mode is open (owner, 2026-12-05).
import { test } from "node:test";
import assert from "node:assert/strict";
import { appAddress } from "./setup.view.shared.ts";

const door = (state: "closed" | "open" | "back", address: string | null = "192.168.1.20") => ({ name: "riva-fasolya.local", address, state });

test("with the internet, the https name: the only address a tablet installs the app from", () => {
  for (const e of [door("closed"), door("back"), null]) {   // a normal day, the name works again, a cloud business's PC
    assert.deepEqual(appAddress({ slug: "riva", emergency: e }),
      { down: false, link: "https://riva.local.fasolya.com/", shown: "https://riva.local.fasolya.com", also: null });
  }
});
test("during an outage, the PC's number on the Wi-Fi, with the .local name beside it", () => {
  assert.deepEqual(appAddress({ slug: "riva", emergency: door("open") }),
    { down: true, link: "http://192.168.1.20/", shown: "http://192.168.1.20", also: "http://riva-fasolya.local" });
});
test("an open door with no address yet keeps the name; a PC that does not know its business shows nothing", () => {
  assert.equal(appAddress({ slug: "riva", emergency: door("open", null) })?.down, false);
  assert.equal(appAddress({ slug: null, emergency: null }), null);
  assert.equal(appAddress(null), null);
});
