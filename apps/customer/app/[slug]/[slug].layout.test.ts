// apps/customer/app/[slug]/[slug].layout.test.ts — a place's page shows only the place and its menu (owner, 2026-12-20):
// the order (how you order, the total, Place order) shows only once a dish is in it, and the install banner is not shown
// here (Install stays in the top bar). Checks the three views' source.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const view = (l: string) => readFileSync(`apps/customer/app/[slug]/[slug].view.${l}.tsx`, "utf8");

test("the order shows only once a dish is in it, on every screen", () => {
  for (const l of ["desktop", "tablet"]) assert.match(view(l), /detail=\{ready && o\.count \? <OrderCard [^>]*withKind/, l);
  assert.doesNotMatch(view("phone"), /KindSwitch|whereLine/, "phone: how you order sits in the order only");
  assert.match(readFileSync("apps/customer/app/menu-parts.tsx", "utf8"), /export function OrderBar[\s\S]*?(?:if \(!o\.count|show = !!o\.count)/);
});

test("no install banner and a visitor's Sign in on every screen", () => {
  for (const l of ["desktop", "tablet", "phone"]) {
    assert.match(view(l), /noInstallBanner/, l);
    assert.match(view(l), /<SignInButton /, l);
  }
});

test("a visitor gets Fasolya's bar only: no sidebar, tabs, Back or \"?\", and no pin star", () => {
  for (const l of ["desktop", "tablet", "phone"]) assert.match(view(l), /<CustomerShell visitor=\{!o\.signedIn\}/, l);
  for (const l of ["desktop", "tablet"]) assert.match(view(l), /star=\{o\.signedIn \? <Star/, l);
  const shell = readFileSync("apps/customer/app/customer-shell.tsx", "utf8");
  const visitor = shell.match(/function VisitorShell[\s\S]*?\n}\n/)![0];
  assert.match(visitor, /<AppLogo \/><\/i><b>Fasolya<\/b>/);
  assert.doesNotMatch(visitor, /HelpButton|\{help\}|TABS|p\.back|p\.detail|Sidebar|sidebar/);
});
