"use client";
// apps/customer/app/frame.tsx — the frame's buttons before the "?" on every page, as designed (parked/apple-design/
// customer.html, Fresh):
//   Scan: opens the camera to read a table's QR code (go.fasolya.com/<slug>/join/<bill>/<code>) and opens that link, which
//   joins the table. Where the browser cannot read QR codes, or the camera is blocked, the window says what to do instead.
//   The bell: how many things wait (alerts.logic.ts); tapped, the notifications grow out of it as separate solid cards,
//   each with its own answer buttons, like the phone's own notifications, and shrink back into it on a tap outside
//   (CLAUDE.md section 8, The bell: no header, no Close, no footer).
// Like the staff app's shell, it reads its own data (the bell's alerts); pages only place it.
import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useRouter } from "next/navigation";
import { AnimatePresence, m } from "motion/react";
import { Bell, ScanLine, Wallet, MessageCircle, Gift } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Button } from "@fasolya/ui/components/Button";
import { Modal } from "@fasolya/ui/components/Modal";
import { useLanguage } from "@fasolya/ui/language";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { useAlerts, type Alert } from "./alerts.logic.ts";
import { money, word, clock } from "./format.ts";
import { useSession } from "./session.tsx";
import type { T } from "./customer-shell.tsx";
import styles from "./frame.module.css";

export function Frame({ t }: { t: T }) {
  const { session } = useSession();
  if (!session?.profile) return null;   // a visitor who is not signed in has nothing waiting and sits at no table
  return <><Scan t={t} /><Bells t={t} /></>;
}

/** A table's QR link, read from the camera: only Fasolya's own join links are opened. */
export function joinPath(text: string): string | null {
  try {
    const u = new URL(text);
    if (!/(^|\.)fasolya\.com$|^localhost$/.test(u.hostname)) return null;
    return /^\/[a-z][a-z0-9-]{1,38}[a-z0-9]\/join\/\d+\/[0-9a-f-]{36}\/?$/.test(u.pathname) ? u.pathname : null;
  } catch { return null; }
}

type Detector = { detect: (v: HTMLVideoElement) => Promise<{ rawValue: string }[]> };

function Scan({ t }: { t: T }) {
  const [open, setOpen] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const video = useRef<HTMLVideoElement>(null);
  const router = useRouter();
  useEffect(() => {
    if (!open) return;
    let stream: MediaStream | null = null, live = true, timer: ReturnType<typeof setTimeout> | undefined;
    const D = (globalThis as { BarcodeDetector?: new (o: { formats: string[] }) => Detector }).BarcodeDetector;
    if (!D) { setProblem("scan.no_reader"); return; }
    const detector = new D({ formats: ["qr_code"] });
    navigator.mediaDevices?.getUserMedia({ video: { facingMode: "environment" } }).then(async (s) => {
      stream = s;
      if (!live || !video.current) return;
      video.current.srcObject = s; await video.current.play().catch(() => {});
      const look = async () => {
        if (!live || !video.current) return;
        const found = await detector.detect(video.current).catch(() => []);
        const path = found.map((f) => joinPath(f.rawValue)).find(Boolean);
        if (path) { setOpen(false); router.push(path); return; }
        if (found.length) setProblem("scan.not_table");
        timer = setTimeout(look, 300);
      };
      void look();
    }, () => setProblem("scan.blocked"));
    return () => { live = false; clearTimeout(timer); stream?.getTracks().forEach((x) => x.stop()); };
  }, [open, router]);
  return (
    <>
      <button type="button" className={styles.tool} data-help="scan" aria-label={t("scan")} onClick={() => { setProblem(null); setOpen(true); }}>
        <Icon icon={ScanLine} size={22} />
      </button>
      <Modal open={open} onClose={() => setOpen(false)} title={t("scan.title")} icon={ScanLine} context={t("scan.context")} closeLabel={t("close")}
        footer={<Button data-help="scan" onClick={() => setOpen(false)}>{t("cancel")}</Button>}>
        <div className={`${styles.cam} ${problem === "scan.blocked" || problem === "scan.no_reader" ? styles.off : ""}`}>
          <video ref={video} playsInline muted />
          <div className={styles.frame} />
        </div>
        <p className={styles.camLine}>{t("scan.line")}</p>
        {problem && <p className={styles.problem} role="alert">{t(problem)}</p>}
      </Modal>
    </>
  );
}

function Bells({ t }: { t: T }) {
  const a = useAlerts(t);
  const bell = useRef<HTMLButtonElement>(null);
  const [origin, setOrigin] = useState("100% 0%");
  const reduce = useReduceMotion();
  const { language } = useLanguage();
  useEffect(() => {   // the cards grow out of the bell: the stack's origin is the bell's spot
    if (!a.open || !bell.current) return;
    const r = bell.current.getBoundingClientRect();
    setOrigin(`${r.left + r.width / 2}px ${r.top + r.height / 2}px`);
  }, [a.open]);
  return (
    <>
      <button ref={bell} type="button" className={`${styles.tool} ${styles.bell}`} data-help="bell" aria-label={t("bell", { n: a.count })} onClick={a.toggle}>
        <Icon icon={Bell} size={22} />{a.count > 0 && <em>{a.count}</em>}
      </button>
      {typeof document !== "undefined" && createPortal(
        <AnimatePresence>
          {a.open && (
            <m.div className={styles.veil} onClick={a.close} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}>
              <m.div className={styles.stack} style={{ transformOrigin: origin }} onClick={(e) => e.stopPropagation()}
                initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.1 }} animate={{ opacity: 1, scale: 1 }}
                exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.1, transition: { duration: 0.2 } }}
                transition={{ duration: 0.42, ease: [0.2, 0.9, 0.25, 1.05] }}>
                {a.alerts.length ? a.alerts.map((x, i) => (
                  <m.div key={x.key} className={styles.card} layout initial={reduce ? false : { opacity: 0, y: -10 }} animate={{ opacity: 1, y: 0 }}
                    exit={{ opacity: 0, height: 0 }} transition={{ delay: reduce ? 0 : 0.12 + i * 0.06, duration: 0.3 }}>
                    <Card t={t} lang={language} a={x} onAnswer={(yes) => void a.answer(x, yes)} />
                  </m.div>
                )) : (
                  <div className={styles.card}><span className={styles.ic}><Icon icon={Bell} size={18} /></span>
                    <div><b>{t("alert.none")}</b><span>{t("alert.none_line")}</span></div></div>
                )}
              </m.div>
            </m.div>
          )}
        </AnimatePresence>, document.body)}
    </>
  );
}

function Card({ t, lang, a, onAnswer }: { t: T; lang: ReturnType<typeof useLanguage>["language"]; a: Alert; onAnswer: (yes: boolean) => void }) {
  const icon = a.kind === "debt" ? Wallet : a.kind === "gift" ? Gift : MessageCircle;
  const title = a.kind === "debt" ? t("alert.debt", { name: a.debt.placeName, amount: money(a.debt.amount, a.debt.currency, lang) })
    : a.kind === "chat" ? t("alert.chat", { name: a.chat.nickname }) : a.kind === "chatok" ? t("alert.chatok", { name: a.chat.nickname })
    : t("alert.gift", { dish: word(a.product, lang) });
  const line = a.kind === "debt" ? t("alert.debt_line") : a.kind === "gift" ? t("alert.gift_line")
    : t("alert.chat_line", { name: a.seat.name, table: a.chat.table ?? "" });
  const at = a.kind === "debt" ? a.debt.createdAt : a.kind === "gift" ? a.at : null;
  return (
    <>
      <span className={`${styles.ic} ${a.kind === "debt" ? styles.debt : ""}`}><Icon icon={icon} size={18} /></span>
      <div className={styles.body}>
        <div className={styles.top}><b>{title}</b>{at && <small>{clock(at, lang)}</small>}</div>
        <span>{line}</span>
        <div className={styles.acts}>
          {a.kind === "debt" && <><Button data-help="alert" onClick={() => onAnswer(false)}>{t("deny")}</Button><Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("confirm")}</Button></>}
          {a.kind === "chat" && <><Button data-help="alert" onClick={() => onAnswer(false)}>{t("decline")}</Button><Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("accept")}</Button></>}
          {a.kind === "chatok" && <Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("open_chat")}</Button>}
          {a.kind === "gift" && <Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("see_table")}</Button>}
        </div>
      </div>
    </>
  );
}
