// scripts/release/deploy-functions.test.ts — the cloud functions the release uploads (deploy-functions.ts): every function
// folder is on its list, with the login check its README names; each is sent with every file it imports, also from another
// function's folder, and never a test file.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { FUNCTIONS, FUNCTIONS_DIR, filesFor, functionFolders, uploadFor } from "./deploy-functions.ts";

test("every function folder is uploaded by the release, and nothing else", () => {
  assert.deepEqual(functionFolders(), Object.keys(FUNCTIONS).sort());
});

test("each function's login check is the one its README names", () => {
  const readme = readFileSync(join(FUNCTIONS_DIR, "README.md"), "utf8");
  for (const [name, { verifyJwt }] of Object.entries(FUNCTIONS)) {
    const row = readme.split("\n").find((l) => l.startsWith(`| \`${name}\` |`));
    assert.ok(row, `${name} has its line in cloud/functions/README.md`);
    assert.match(row, verifyJwt ? /JWT checking on/ : /JWT checking off/, name);
  }
});

test("a function is sent with every file it imports, from any function's folder, never its tests", () => {
  assert.deepEqual(filesFor("customer-signup"),
    ["customer-api/api.ts", "customer-signup/index.ts", "customer-signup/signup.ts", "staff-login/login.ts"]);
  // since 2026-12-23 every function reads its request with customer-api's readText (cloud/functions/README.md)
  assert.deepEqual(filesFor("staff-login"), ["customer-api/api.ts", "staff-login/index.ts", "staff-login/login.ts"]);
  assert.deepEqual(filesFor("shop-pc-dns"), ["customer-api/api.ts", "shop-pc-dns/dns.ts", "shop-pc-dns/index.ts"]);
  for (const name of functionFolders()) assert.ok(filesFor(name).every((f) => !f.endsWith(".test.ts")), name);
});

test("the upload names its entry point, its login check and each file by its path", () => {
  const form = uploadFor("customer-signup");
  assert.deepEqual(JSON.parse(String(form.get("metadata"))),
    { name: "customer-signup", entrypoint_path: "customer-signup/index.ts", verify_jwt: false });
  assert.deepEqual(form.getAll("file").map((f) => (f as File).name), filesFor("customer-signup"));
  assert.throws(() => uploadFor("not-a-function"), /not in FUNCTIONS/);
});
