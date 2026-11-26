// apps/staff/app/login/login.test.ts — after logging in, the app only ever goes to one of its own pages: a link that
// says ?next=https://evil.example cannot send a person who just typed their password to another site.
import { test } from "node:test";
import assert from "node:assert/strict";
import { nextPage } from "./login.next.ts";

test("goes back to the page that asked for the login, or home", () => {
  assert.equal(nextPage("?next=%2Fonline-orders%2F", "/home/"), "/online-orders/");
  assert.equal(nextPage("", "/home/"), "/home/");
});
test("never to another site", () => {
  for (const bad of ["?next=https://evil.example", "?next=//evil.example", "?next=/\\evil.example", "?next=javascript:alert(1)"])
    assert.equal(nextPage(bad, "/home/"), "/home/", bad);
});
