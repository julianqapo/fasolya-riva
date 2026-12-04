// apps/staff/app/login/login.test.ts — after logging in, the app only ever goes to one of its own pages: a link that
// says ?next=https://evil.example cannot send a person who just logged in to another site.
import { test } from "node:test";
import assert from "node:assert/strict";
import { nextPage } from "./login.next.ts";

test("goes back to the page that asked for the login, or home", () => {
  assert.equal(nextPage("?next=%2Fonline-orders%2F", "/home/"), "/online-orders/");
  assert.equal(nextPage("?next=%2Fbill%2F%3Fid%3D412", "/home/"), "/bill/?id=412", "with what it asked for");
  assert.equal(nextPage("", "/home/"), "/home/");
});
test("never to another site", () => {
  // a tab, a line end or a dot hides the second slash from a check of the first letters; the browser still reads //evil.example
  for (const bad of ["?next=https://evil.example", "?next=//evil.example", "?next=/\\evil.example", "?next=/%09/evil.example", "?next=/%0A/evil.example",
    "?next=/%0D%5Cevil.example", "?next=/.//evil.example", "?next=/x/..//evil.example", "?next=%09//evil.example", "?next=javascript:alert(1)", "?next=//"])
    assert.equal(nextPage(bad, "/home/"), "/home/", bad);
});
