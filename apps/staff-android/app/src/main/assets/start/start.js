// apps/staff-android/.../start/start.js — the states of the Android app's first screen (index.html). MainActivity opens it with
// ?state=…&name=…, or calls show(state, name) while it is open; its buttons are links to fasolya-app://… (MainActivity: command).
//   ask          which shop is this device for? (name: written already)
//   looking      the shop PC is being looked for
//   wrong        what was written is no link name
//   missing      nobody was found under that name; stranger: something answered that is not the shop's PC
//   unreachable  the shop chosen before does not answer; refused: something else answers in its place. Asked again by itself
//   old          this device's Android System WebView is too old
const $ = (id) => document.getElementById(id);

// the device's language when the app has it, else Arabic (the staff app's own rule: shared/ui/i18n.ts, deviceLanguage)
const LANGUAGE = (navigator.languages || [navigator.language]).map((l) => l.toLowerCase().split("-")[0]).map((l) => (l === "ckb" ? "ku" : l))
  .find((l) => WORDS[l]) || "ar";
document.documentElement.lang = LANGUAGE === "ku" ? "ckb" : LANGUAGE;
document.documentElement.dir = LANGUAGE === "en" ? "ltr" : "rtl";
const t = (key) => WORDS[LANGUAGE][key];

const RETRY_MS = 5000, ANSWER_MS = 25000;
let shop = null, timer = 0, fadeTimer = 0, now = null;
function go(what, name) { location.href = `fasolya-app://${what}${name ? `?name=${encodeURIComponent(name)}` : ""}`; }

function draw(state) {
  const asks = state === "ask" || state === "looking" || state === "wrong" || state === "missing" || state === "stranger";
  const waits = state === "unreachable" || state === "refused", found = state === "refused" ? "stranger" : state;
  $("title").textContent = t(state === "ask" || state === "looking" || state === "wrong" ? "ask.title" : `${found}.title`);
  $("line").textContent = state === "old" ? t("old.line") : t("ask.line");
  $("line").hidden = !(state === "ask" || state === "looking" || state === "wrong" || state === "old");
  $("form").hidden = !asks;
  $("name").disabled = $("open").disabled = state === "looking";
  $("open").textContent = t(state === "looking" ? "looking" : "ask.open");
  $("wrong").textContent = t("wrong");
  $("wrong").hidden = state !== "wrong";
  $("checks").replaceChildren(...[1, 2].map((n) => t(`${found}.${n}`)).filter((x) => x && (state !== "ask")).map((x) => {
    const li = document.createElement("li");
    li.textContent = x;
    return li;
  }));
  $("checks").hidden = !$("checks").children.length;
  $("retrying").textContent = t("retrying");
  $("retrying").hidden = !waits;
  $("other").textContent = t("other");
  $("other").hidden = !waits;
  $("update").textContent = t("old.update");
  $("update").hidden = state !== "old";
}

/** Called by MainActivity too. The same state again (asked again, still nothing) redraws nothing. */
function show(state, name) {
  clearTimeout(timer);
  clearTimeout(fadeTimer);
  if (name) shop = name;
  if (name && document.activeElement !== $("name")) $("name").value = name;
  if (state === "unreachable" || state === "refused") timer = setTimeout(again, RETRY_MS);
  if (state === now) return;
  const first = now === null;
  now = state;
  if (first) { $("part").classList.remove("away"); draw(state); return; }
  // out, then in: nothing jumps
  $("part").classList.add("away");
  fadeTimer = setTimeout(() => { draw(now); $("part").classList.remove("away"); }, matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 180);
}
/** Looks again; if the app never says how it went, once more later. */
function again() { timer = setTimeout(again, ANSWER_MS); go("retry", shop); }

$("label").textContent = t("ask.name");
$("form").addEventListener("submit", (e) => {
  e.preventDefault();
  const name = $("name").value.trim();
  if (!name || now === "looking") { $("name").focus(); return; }
  $("name").blur();
  show("looking", null);
  go("open", name);
});
$("other").addEventListener("click", () => { clearTimeout(timer); show("ask", null); go("cancel"); });
$("update").addEventListener("click", () => go("update"));

const query = new URLSearchParams(location.search);
show(query.get("state") || "ask", query.get("name"));
