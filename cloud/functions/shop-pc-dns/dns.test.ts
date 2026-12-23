// cloud/functions/shop-pc-dns/dns.test.ts — the shop PC's DNS records (dns.ts): only a private address, only a Let's Encrypt
// value, only the caller's own name; the A record changed in place, the TXT record added and removed, and never more than one
// of each per shop (2026-12-22), against a pretend Cloudflare (it holds no business's data, and a test may not write real records).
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

type Rec = { id: string; type: string; name: string; content: string };
const CF = { token: "t", zone: "z" };
const HOST = "riva.local.fasolya.com", CHALLENGE = "_acme-challenge.riva.local.fasolya.com";
/** A Let's Encrypt value: 43 characters, another one for each number. */
const value = (n: number) => String(n).padStart(43, "a");

/** A pretend Cloudflare that keeps its records as the real one does: lists by kind and name (100 unless asked for more), refuses an
 *  identical record, answers 404 for one that is gone. calls: what it was asked. */
function cloudflare(start: Rec[] = []) {
  const records = start.map((r) => ({ ...r })), calls: string[] = [];
  let made = 0;
  const doFetch = (async (url: string, init?: RequestInit) => {
    const at = new URL(url), method = init?.method ?? "GET", id = at.pathname.split("/dns_records")[1].slice(1);
    calls.push(`${method} ${id || at.searchParams.get("type") || ""}`.trim());
    await new Promise((r) => setImmediate(r));   // calls made at the same moment really mix, as on the internet
    const answer = (status: number, result: unknown) => new Response(JSON.stringify({ success: status === 200, result }), { status });
    const body = init?.body ? JSON.parse(String(init.body)) as Omit<Rec, "id"> : null;
    if (method === "GET") return answer(200, records.filter((r) => r.type === at.searchParams.get("type") && r.name === at.searchParams.get("name"))
      .slice(0, Number(at.searchParams.get("per_page") ?? 100)).map((r) => ({ ...r })));
    if (method === "POST") {
      if (records.some((r) => r.type === body!.type && r.name === body!.name && r.content === body!.content)) return answer(400, null);
      const rec = { id: `n${String(++made).padStart(4, "0")}`, ...body! };
      records.push(rec);
      return answer(200, { ...rec });
    }
    const i = records.findIndex((r) => r.id === id);
    if (i < 0) return answer(404, null);
    if (method === "PUT") Object.assign(records[i], body); else records.splice(i, 1);
    return answer(200, { id });
  }) as typeof fetch;
  return { records, calls, doFetch, at: (name: string) => records.filter((r) => r.name === name).map((r) => r.content) };
}

test("the A record is changed in place; the challenge is added, then removed", async () => {
  const cf = cloudflare([{ id: "r1", type: "A", name: HOST, content: "192.168.1.5" }]);
  await apply({ action: "address", ip: "192.168.1.20" }, "riva", CF, cf.doFetch);
  assert.deepEqual(cf.calls, ["GET A", "PUT r1"], "changed in place");
  assert.deepEqual(cf.at(HOST), ["192.168.1.20"]);
  await apply({ action: "challenge", value: value(1) }, "riva", CF, cf.doFetch);
  assert.deepEqual(cf.at(CHALLENGE), [`"${value(1)}"`]);
  await apply({ action: "challenge_done", value: value(1) }, "riva", CF, cf.doFetch);
  assert.deepEqual(cf.at(CHALLENGE), [], "removed once used");
  await apply({ action: "challenge_done", value: value(1) }, "riva", CF, cf.doFetch);   // said twice: nothing left to do
  assert.deepEqual(cf.at(HOST), ["192.168.1.20"], "the address stays");
});

// The hole (2026-12-22): each challenge added one more record, for ever, and fasolya.com holds a limited number of them (200 on
// Cloudflare's free plan). Full, no shop could get its certificate.
test("300 challenges in a row leave one record, the last one", async () => {
  const cf = cloudflare();
  for (let n = 1; n <= 300; n++) await apply({ action: "challenge", value: value(n) }, "riva", CF, cf.doFetch);
  assert.deepEqual(cf.at(CHALLENGE), [`"${value(300)}"`]);
});

test("records left from before are cleaned by the next challenge; another shop's are never touched", async () => {
  const others: Rec[] = [{ id: "b1", type: "TXT", name: "_acme-challenge.adam.local.fasolya.com", content: `"${value(7)}"` },
    { id: "b2", type: "A", name: "adam.local.fasolya.com", content: "192.168.1.9" }, { id: "b3", type: "TXT", name: "fasolya.com", content: '"v=spf1"' }];
  const cf = cloudflare([...others, { id: "t1", type: "TXT", name: CHALLENGE, content: `"${value(1)}"` },
    ...Array.from({ length: 150 }, (_, n) => ({ id: `u${n}`, type: "TXT", name: CHALLENGE, content: `"${value(100 + n)}"` }))]);
  await apply({ action: "challenge", value: value(4) }, "riva", CF, cf.doFetch);
  assert.deepEqual(cf.at(CHALLENGE), [`"${value(4)}"`], "all 151 of them, not only the first 100 listed");
  assert.deepEqual(cf.records.filter((r) => r.id.startsWith("b")), others);
});

test("the same challenge asked again (its answer was lost) is not refused", async () => {
  const cf = cloudflare();
  await apply({ action: "challenge", value: value(1) }, "riva", CF, cf.doFetch);
  await apply({ action: "challenge", value: value(1) }, "riva", CF, cf.doFetch);
  assert.deepEqual(cf.at(CHALLENGE), [`"${value(1)}"`]);
});

test("asked many times at the same moment: one record of each kind is left, never none", async () => {
  const cf = cloudflare();
  const many = Array.from({ length: 40 }, (_, n) => n + 1);
  await Promise.all(many.map((n) => apply({ action: "challenge", value: value(n) }, "riva", CF, cf.doFetch)));
  assert.equal(cf.at(CHALLENGE).length, 1);
  await Promise.all(many.map((n) => apply({ action: "address", ip: `192.168.1.${n}` }, "riva", CF, cf.doFetch)));
  assert.equal(cf.at(HOST).length, 1, "a shop PC whose name points nowhere is found by no tablet");
});
