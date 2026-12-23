// apps/staff-android/.../page.js — put into the shop PC's own page before it runs (MainActivity: open), for what a browser does and
// Android's window does not by itself: printing, saving a file the page made, and the clock's bar in the page's own colour.
// It asks through fasolyaApp, which Android gives only to a page of this shop PC's own address.
(() => {
  const app = window.fasolyaApp;
  if (!app || window !== window.top) return;
  const ask = (what) => app.postMessage(JSON.stringify(what));

  window.print = () => ask({ do: "print" });

  // shared/ui/qr-image.ts (saveFile): a link to a file the page made, clicked by the page itself
  document.addEventListener("click", (e) => {
    const a = e.target instanceof Element ? e.target.closest("a[download]") : null;
    if (!a || !a.href.startsWith("blob:")) return;
    e.preventDefault();
    fetch(a.href).then((r) => r.blob()).then((b) => {
      const read = new FileReader();
      read.onload = () => ask({ do: "save", name: a.download, type: b.type, data: String(read.result).split(",")[1] ?? "" });
      read.readAsDataURL(b);
    }).catch(() => undefined);
  }, true);

  // the staff app's top bar and menu are bg-surface; it changes with Light and Dark (<html data-theme>)
  let last = "";
  const look = () => {
    const color = getComputedStyle(document.documentElement).getPropertyValue("--bg-surface").trim();
    if (/^#[0-9a-f]{6}$/i.test(color) && color !== last) { last = color; ask({ do: "look", color }); }
  };
  const start = () => { look(); new MutationObserver(look).observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme", "style"] }); };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start); else start();
  window.addEventListener("load", look);
})();
