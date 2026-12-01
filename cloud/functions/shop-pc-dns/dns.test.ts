// cloud/functions/shop-pc-dns/dns.test.ts — the shop PC's DNS records (dns.ts): only a private address, only a Let's Encrypt
// value, only the caller's own name; the A record changed in place, the TXT record added and removed, against a pretend
// Cloudflare.
import { test } from "node:test";
import assert from "node:assert/strict";
import { apply, names, privateAddress, readAction } from "./dns.ts";

test("only a private address, only a Let's Encrypt value, nothing else", () => {
  assert.ok(privateAddress("192.168.1.20") && privateAddress("10.0.0.5") && privateAddress("172.20.1.1"));
  for (const ip of ["8.8.8.8", "172.32.0.1", "127.0.0.1", "192.168.1.256", "fe80::1", "", null]) assert.equal(privateAddress(ip), false, String(ip));
  assert.deepEqual(readAction({ action: "address", ip: "192.168.1.20" }), { action: "address", ip: "192.168.1.20" });
  assert.equal(readAction({ action: "address", ip: "1.2.3.4" }), null, "never a public address");
  const v = "a".repeat(43);
  assert.deepEqual(readAction({ action: "challenge", value: v }), { action: "challenge", value: v });
  assert.equal(readAction({ action: "challenge", value: "x" }), null);
  assert.equal(readAction({ action: "challenge", value: `${"a".repeat(40)}"; ` }), null, "nothing that is not the value");
  assert.equal(readAction({ action: "delete_everything" }), null);
  assert.equal(names("riva")?.host, "riva.local.fasolya.com");
  assert.equal(names("../x"), null);
});

test("against a pretend Cloudflare: the A record changed in place; the challenge added, then removed", async () => {
  const calls: string[] = [];
  const records = [{ id: "r1", type: "A", name: "riva.local.fasolya.com", content: "192.168.1.5" }];
  const fake = (async (url: string, init?: RequestInit) => {
    calls.push(`${init?.method ?? "GET"} ${url.replace("https://api.cloudflare.com/client/v4/zones/z/dns_records", "")}`);
    const ok = (result: unknown) => new Response(JSON.stringify({ success: true, result }), { status: 200 });
    if (!init?.method) return ok(url.includes("type=A") ? records : [{ id: "t1", type: "TXT", content: `"${"b".repeat(43)}"` }]);
    return ok({});
  }) as typeof fetch;
  await apply({ action: "address", ip: "192.168.1.20" }, "riva", { token: "t", zone: "z" }, fake);
  assert.deepEqual(calls.slice(0, 2), ["GET ?type=A&name=riva.local.fasolya.com", "PUT /r1"], "changed in place");
  calls.length = 0;
  await apply({ action: "challenge", value: "b".repeat(43) }, "riva", { token: "t", zone: "z" }, fake);
  assert.deepEqual(calls, ["POST "]);
  calls.length = 0;
  await apply({ action: "challenge_done", value: "b".repeat(43) }, "riva", { token: "t", zone: "z" }, fake);
  assert.deepEqual(calls, ["GET ?type=TXT&name=_acme-challenge.riva.local.fasolya.com", "DELETE /t1"]);
});
