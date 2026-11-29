// apps/staff/app/unknown-address/unknown-address.test.ts — the "Page not found" page shows back the address the person
// typed, and nothing else a link could slip in.
import { test } from "node:test";
import assert from "node:assert/strict";
import { askedAddress } from "./unknown-address.address.ts";

test("the address Cloudflare passes on (?from=) is shown", () => {
  assert.equal(askedAddress("?from=foo.fasolya.com", "restaurant.fasolya.com", false), "foo.fasolya.com");
  assert.equal(askedAddress("?from=FOO.Fasolya.com", "restaurant.fasolya.com", false), "foo.fasolya.com");
});
test("without ?from=, the page's own address when it is the unknown one", () => {
  assert.equal(askedAddress("", "restaurnt.fasolya.com", true), "restaurnt.fasolya.com");
  assert.equal(askedAddress("", "restaurant.fasolya.com", false), null);
});
test("a link cannot make the page say anything but an address name", () => {
  for (const bad of ["?from=<b>hi</b>", "?from=Call%20us%20on%20555", "?from=https://evil.example", "?from=" + "a".repeat(300)])
    assert.equal(askedAddress(bad, "restaurant.fasolya.com", false), null, bad);
});
