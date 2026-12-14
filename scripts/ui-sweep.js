// scripts/ui-sweep.js — the screen sweep (CLAUDE.md section 6, STRICT SCREEN RULES 29; docs/shared/ui/test-checklist.md
// section 3). Paste this file's text into the browser's console, or run it with the browser tool's JavaScript, on any page
// of any Fasolya app; open each window and run it again. It answers in one line what it found on the screen as it is now:
//   ps     how far the page itself scrolls (must be 0: FITS THE SCREEN)
//   ss     how far the page scrolls sideways (must be 0)
//   squash parts that clip (overflow: hidden) whose content is taller than them: a card shrunk in a short column (rule 22)
//   overlap parts lying on top of their neighbours by more than 6px (rule 19)
//   cut    text wider than the box that clips it (rule 14)
//   off    buttons, links and titles outside the screen and not inside a part that scrolls (rule 15)
//   crowd  stacked fields, lists or notes in an open window closer than 6px (rule 25)
//   touch  two buttons or links side by side or stacked less than 4px apart, as far as they are seen (rule 19; Expenses' Kinds
//          and + Expense touched)
//   help   the page's "?" not on its title's line in the top bar (rule 6; the Floor's fell under its title at 1280, 2026-12-06)
// Every list must be empty, and no `moving` answer. Why a script: checking by eye that a page does not scroll let a squashed card, touching fields
// and a blank label reach the owner, one at a time (owner, 2026-12-01).
// First it checks that nothing is still moving: a page slides up 8px as it fades in (customer-shell.tsx `enter`), and a
// hidden test browser pauses that half way. Measured then, the page sits 8px low and shows faults that are not there
// (2026-12-02: "8px over the tab bar" and "the frame taller than the screen" on every page). So while any part is moving
// it answers only {moving: [...], note} and lists no faults: show the browser, wait, run it again.
// Icons (svg) and the dev tools' own badge are skipped.
(() => {
  const W = innerWidth, H = innerHeight, d = document.documentElement;
  // moving = a finite animation not finished (endless ones, like a pulsing placeholder, never end and are left out), or
  // a part the motion library is still placing: its own style holds a shift, a scale or an opacity it has not reached
  const wins = [...document.querySelectorAll("dialog[open], [role=dialog]")], front = wins[wins.length - 1];
  const behind = (e) => wins.some((w) => w !== front && (w.contains(e) || e.contains(w)) && !e.contains(front));
  const busy = (e) => {
    const st = e.style, c = getComputedStyle(e);
    if (!st.transform && !st.opacity) return false;
    // a window's veil and its line of light rest half seen; taken for moving, no open window was ever measured (2026-12-03).
    // Anything inside a hidden part too: Inventory's stock bars are drawn with a fixed scaleX, and were taken for moving
    // on every size, so Inventory was never measured (2026-12-06)
    if (e.closest('[aria-hidden="true"]')) return false;
    // a window with another window opened from it steps back and rests at 0.7 and 96% (Modal.tsx); taken for moving, no
    // window opened from a window was ever measured (2026-12-07: an invoice's Pay, Discount and Receive stock)
    if (behind(e)) return false;
    // a part placed by a shift on purpose: the help panel where the person left it, a window moved aside beside it
    // (data-rests-moved; HelpPanel.tsx, help-dock.ts, 2026-12-13); a running animation is still caught by getAnimations
    if (e.hasAttribute("data-rests-moved")) return false;
    const m = new DOMMatrixReadOnly(c.transform === "none" ? undefined : c.transform);
    return Math.abs(m.m41) > 0.5 || Math.abs(m.m42) > 0.5 || Math.abs(m.a - 1) > 0.01 || (st.opacity !== "" && +c.opacity > 0 && +c.opacity < 1)
      || (st.opacity !== "" && +c.opacity === 0 && e.getBoundingClientRect().height > 40);
  };
  const tag = (e) => (e.dataset?.help || e.tagName.toLowerCase()) + (typeof e.className === "string" && e.className ? "." + e.className.split(" ")[0].replace(/^[^_]*__/, "").replace(/__.*/, "") : "");
  const moving = [...new Set([
    ...document.getAnimations().filter((a) => a.playState !== "finished" && a.effect?.getTiming().iterations !== Infinity).map((a) => a.effect?.target).filter(Boolean),
    ...[...document.querySelectorAll("body *")].filter((e) => !e.closest("nextjs-portal") && !e.closest("svg") && busy(e)),
  ].map(tag))];
  if (moving.length) return JSON.stringify({ size: `${W}x${H}`, page: location.pathname + location.search, moving: moving.slice(0, 8),
    note: "Still moving: nothing measured. Show the browser, wait a moment, run it again." });
  const name = (e) => (e.dataset?.help || e.getAttribute("role") || e.tagName.toLowerCase())
    + (typeof e.className === "string" && e.className ? "." + e.className.split(" ")[0].replace(/^[^_]*__/, "").replace(/__.*/, "") : "")
    + ":" + (e.innerText || "").trim().slice(0, 18).replace(/\n/g, " ");
  const inScroller = (e) => { for (let p = e.parentElement; p; p = p.parentElement) { const c = getComputedStyle(p); if (/auto|scroll/.test(c.overflowY + c.overflowX)) return true; } return false; };
  const all = [...document.querySelectorAll("body *")].filter((e) => !e.closest("nextjs-portal") && !e.closest("svg"));
  const out = { size: `${W}x${H}`, page: location.pathname + location.search, ps: d.scrollHeight - H, ss: d.scrollWidth - W, squash: [], overlap: [], cut: [], off: [], crowd: [], touch: [] };
  for (const e of all) {
    const c = getComputedStyle(e);
    if (c.display === "none" || c.visibility === "hidden") continue;
    const r = e.getBoundingClientRect();
    if (!r.width && !r.height) continue;
    // a crop square holds a photo larger than itself on purpose: the photo editor's picture placed by its matrix
    // (data-rests-moved, PhotoEditor.tsx; a tall photo was reported squashed, 2026-12-13)
    if (/hidden|clip/.test(c.overflowY) && e.children.length && !e.querySelector(":scope > [data-rests-moved]") && e.scrollHeight > e.clientHeight + 2) out.squash.push(`${name(e)} ${e.clientHeight}<${e.scrollHeight}`);
    // a word kept only for screen readers is clipped to 1px on purpose (the password rules' "missing", 2026-12-07)
    if (/hidden|clip/.test(c.overflowX) && e.clientWidth > 1 && e.textContent.trim() && e.scrollWidth > e.clientWidth + 2) out.cut.push(`${name(e)} w${e.clientWidth}<${e.scrollWidth}`);
    if (e.matches("button,a,input,select,[role=radio],h1,h2") && (r.bottom > H + 1 || r.right > W + 1 || r.left < -1) && !inScroller(e)) out.off.push(name(e));
  }
  for (const p of all) {
    // a part not seen (opacity 0) may wait on top of another: the password rules' tick over its empty circle (2026-12-07)
    const kids = [...p.children].filter((k) => { const c = getComputedStyle(k), r = k.getBoundingClientRect(); return c.position !== "absolute" && c.position !== "fixed" && c.display !== "none" && +c.opacity > 0 && r.width > 0 && r.height > 0; });
    for (let i = 0; i < kids.length; i++) for (let j = i + 1; j < kids.length; j++) {
      const a = kids[i].getBoundingClientRect(), b = kids[j].getBoundingClientRect();
      if (Math.min(a.right, b.right) - Math.max(a.left, b.left) > 6 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 6) out.overlap.push(`${name(kids[i])} X ${name(kids[j])}`);
    }
  }
  const openWin = front;   // with a window open, only the front one's buttons count (not the one behind it)
  const pressable = (openWin ? all.filter((e) => openWin.contains(e)) : all).filter((e) => e.matches("button,a,[role=radio]") && e.getBoundingClientRect().width > 0 && !e.closest("[role=radiogroup],[role=tablist],nav"));   // a tab bar's and a switch's parts sit together on purpose
  // only the part a person sees: a card scrolled half out of its list ends where the list ends (the menu's dish above the
  // phone's "View order" bar, 2026-12-07); one scrolled out completely is not there
  const seen = (e) => { let { top, bottom, left, right } = e.getBoundingClientRect();
    for (let p = e.parentElement; p; p = p.parentElement) { const c = getComputedStyle(p); if (!/auto|scroll|hidden|clip/.test(c.overflowY + c.overflowX)) continue;
      const q = p.getBoundingClientRect(); top = Math.max(top, q.top); bottom = Math.min(bottom, q.bottom); left = Math.max(left, q.left); right = Math.min(right, q.right); }
    return bottom - top > 1 && right - left > 1 ? { top, bottom, left, right } : null; };
  for (let i = 0; i < pressable.length; i++) for (let j = i + 1; j < pressable.length; j++) {
    const a = seen(pressable[i]), b = seen(pressable[j]);
    if (!a || !b) continue;
    if (pressable[i].contains(pressable[j]) || pressable[j].contains(pressable[i])) continue;
    const vOver = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top), hOver = Math.min(a.right, b.right) - Math.max(a.left, b.left);
    const hGap = Math.max(a.left, b.left) - Math.min(a.right, b.right), vGap = Math.max(a.top, b.top) - Math.min(a.bottom, b.bottom);
    // rows of one list sit together on purpose (rule 19): seen from the list that holds both, each sits in its own row of
    // one width; a switch inside its row counts as that row (Account's notifications switch between Language and Install, 2026-12-07)
    const rowOf = (e, list) => { while (e.parentElement !== list) e = e.parentElement; return e.getBoundingClientRect(); };
    let list = pressable[i].parentElement; while (!list.contains(pressable[j])) list = list.parentElement;
    const ra = rowOf(pressable[i], list), rb = rowOf(pressable[j], list);
    const listRows = hOver > 8 && Math.abs(ra.width - rb.width) < 2 && Math.abs(Math.max(ra.top, rb.top) - Math.min(ra.bottom, rb.bottom)) < 2;
    if ((vOver > 8 && hGap >= 0 && hGap < 4) || (!listRows && hOver > 8 && vGap >= 0 && vGap < 4)) out.touch.push(`${name(pressable[i])} | ${name(pressable[j])}`);
  }
  const win = front;
  if (win) for (const p of win.querySelectorAll("*")) {
    const kids = [...p.children].filter((k) => { const r = k.getBoundingClientRect(); return getComputedStyle(k).position !== "absolute" && r.height > 20 && r.width > 40
      && (k.matches("input,label,section,ol,ul,p") || /inset|field|form/.test(String(k.className)) || k.querySelector("input")); });
    for (let i = 1; i < kids.length; i++) {
      const a = kids[i - 1].getBoundingClientRect(), b = kids[i].getBoundingClientRect(), gap = b.top - a.bottom;
      if (Math.abs(a.left - b.left) < 40 && gap >= 0 && gap < 6) out.crowd.push(`${name(kids[i - 1])} | ${name(kids[i])} gap ${Math.round(gap)}`);
    }
  }
  // the "?" is the last thing on the title's line (a large screen's or tablet's top bar; the phone's sits above its large title)
  const h1 = document.querySelector("header h1"), help = h1 && h1.closest("header").querySelector('[data-help="page-help"]');
  out.help = [];
  if (h1 && help && h1.closest("header") === help.closest("header") && getComputedStyle(h1.closest("header")).flexWrap === "wrap") {
    const a = h1.parentElement.getBoundingClientRect(), b = help.getBoundingClientRect();
    if (b.top > a.bottom - 2) out.help.push(`"?" ${Math.round(b.top - a.top)}px under the title`);
  }
  for (const k of ["squash", "overlap", "cut", "off", "crowd", "touch", "help"]) out[k] = [...new Set(out[k])].slice(0, 15);
  return JSON.stringify(out);
})();
