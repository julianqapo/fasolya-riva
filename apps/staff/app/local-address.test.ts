// apps/staff/app/local-address.test.ts — which addresses are a shop PC (local-address.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { isShopPcAddress } from "./local-address.ts";

test("a shop PC's addresses", () => {
  for (const host of ["riva.local.fasolya.com", "Riva.Local.Fasolya.com.", "riva-fasolya.local", "riva.local.localhost",
    "192.168.1.20", "10.0.0.5", "172.16.0.1", "172.31.255.255"]) assert.ok(isShopPcAddress(host), host);
});

test("never the cloud, a public address, or a look-alike", () => {
  for (const host of ["restaurant.fasolya.com", "fasolya.com", "go.fasolya.com", "restaurant.localhost", "localhost",
    "riva.local.fasolya.com.evil.com", "evil.com/riva.local.fasolya.com", "8.8.8.8", "172.32.0.1", "192.169.1.1",
    "192.168.1.256", "a.b.local.fasolya.com", "fasolya-staff-abc.vercel.app"]) assert.ok(!isShopPcAddress(host), host);
});
