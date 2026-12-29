"use client";
// apps/customer/app/frame.tsx — the frame's buttons before the "?" on every page, as designed (parked/apple-design/
// customer.html, Fresh):
//   Scan: opens the camera to read a table's QR code (go.fasolya.com/<slug>/join/<bill>/<code>) and opens that link, which
//   joins the table. Where the browser cannot read QR codes, or the camera is blocked, the window says what to do instead.
//   The bell: how many things wait (alerts.logic.ts); tapped, the shared Notifications grow out of it as separate solid
//   cards, each with its own answer buttons, like the phone's own notifications, and shrink back into it on a tap outside
//   (CLAUDE.md section 8, The bell: no header, no Close, no footer).
// Like the staff app's shell, it reads its own data (the bell's alerts); pages only place it.
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useContext, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { Bell, ScanLine, Wallet, MessageCircle, Gift } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Button } from "./ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { Modal } from "@fasolya/ui/components/Modal";
import { useLanguage } from "@fasolya/ui/language";
import { Notifications, type Notice } from "@fasolya/ui/components/Notifications";
import { useAlerts, type Alert } from "./alerts.logic.ts";
import { money, word, clock } from "./format.ts";
import { useSession } from "./session.tsx";
import { PageTitle, type T } from "./customer-shell.tsx";
import { openCamera } from "@fasolya/ui/camera";
import { frameWindows } from "./frame-help.ts";
import styles from "./frame.module.css";
import ui from "./ui.module.css";
import { profileComplete } from "@fasolya/services/customer";

export function Frame({ t }: { t: T }) {
  const { session } = useSession();
  if (!profileComplete(session?.profile)) return null;   // a visitor not signed in (or before the name step) has nothing waiting and sits at no table
  return <><Scan t={t} /><Bells key={session.profile.id} t={t} /></>;   // a new bell for each customer: never the last one's cards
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
  const where = useContext(PageTitle);   // the window's header says the page it was opened on, as designed
  const [open, setOpen] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const video = useRef<HTMLVideoElement>(null);
  const router = useRouter();
  useEffect(() => {
    if (!open) return;
    let live = true, timer: ReturnType<typeof setTimeout> | undefined;
    const D = (globalThis as { BarcodeDetector?: new (o: { formats: string[] }) => Detector }).BarcodeDetector;
    if (!D) { setProblem("scan.no_reader"); return; }
    const detector = new D({ formats: ["qr_code"] });
    const camera = navigator.mediaDevices as MediaDevices | undefined;   // none on a page without https
    const close = openCamera(camera && (() => camera.getUserMedia({ video: { facingMode: "environment" } })), async (s) => {
      if (!video.current) return;
      video.current.srcObject = s; await video.current.play().catch(() => {});
      const look = async () => {
        if (!live || !video.current) return;
        const found = await detector.detect(video.current).catch(() => []);
        if (!live) return;
        const path = found.map((f) => joinPath(f.rawValue)).find(Boolean);
        if (path) { setOpen(false); router.push(path); return; }
        if (found.length) setProblem("scan.not_table");
        timer = setTimeout(look, 300);
      };
      void look();
    }, () => setProblem("scan.blocked"));
    return () => { live = false; clearTimeout(timer); close(); };
  }, [open, router]);
  return (
    <>
      <button type="button" className={styles.tool} data-help="scan" aria-label={t("scan")} onClick={() => { setProblem(null); setOpen(true); }}>
        <Icon icon={ScanLine} size={22} />
      </button>
      <Modal open={open} onClose={() => setOpen(false)} title={t("scan.title")} icon={ScanLine} context={where || t("scan.context")} closeLabel={t("close")} help={{ of: frameWindows.windows.scan, t }}
        footer={<Button touch data-help="obvious" onClick={() => setOpen(false)}>{t("cancel")}</Button>}>
        <div className={`${styles.cam} ${problem === "scan.blocked" || problem === "scan.no_reader" ? styles.off : ""}`}>
          <video ref={video} playsInline muted />
          <div className={styles.frame} />
        </div>
        <p className={styles.camLine}>{t("scan.line")}</p>
        <Reveal show={!!problem}><p className={styles.problem} role="alert">{problem ? t(problem) : ""}</p></Reveal>   {/* slides in, never pops (NOTHING POPS IN) */}
      </Modal>
    </>
  );
}

function Bells({ t }: { t: T }) {
  const a = useAlerts(t);
  const bell = useRef<HTMLButtonElement>(null);
  const { language } = useLanguage();
  return (
    <>
      <button ref={bell} type="button" className={`${styles.tool} ${styles.bell}`} data-help="bell" aria-label={t("bell", { n: a.count })} onClick={a.toggle}>
        <Icon icon={Bell} size={22} />{a.count > 0 && <em>{a.count}</em>}
      </button>
      <Notifications open={a.open} onClose={a.close} from={bell} empty={{ title: t("alert.none"), line: t("alert.none_line") }}
        notices={a.alerts.map((x) => notice(t, language, x, a.named, (yes, idContact) => void a.answer(x, yes, idContact)))} />
    </>
  );
}

/** A debt asked before it exists (DEBT CONFIRMED FIRST RULE): the phone the place may call, chosen among the customer's own
 *  (the first unless they tap another), then Deny or Confirm; with no name yet (a Face ID account asks none), "Add your name",
 *  and with no phone yet, "Add a phone", open Account. Why: the place calls about the debt by name, on that phone; it sees
 *  both only once they confirm. */
function AskActions({ t, phones, named, onAnswer }: { t: T; phones: { id: number; phone: string }[]; named: boolean;
  onAnswer: (yes: boolean, idContact?: number | null) => void }) {
  const [picked, setPick] = useState<number | null>(null);
  // the phone tapped while it is still saved, else the first: phones read after the card first showed count too
  const pick = phones.some((c) => c.id === picked) ? picked : phones[0]?.id ?? null;
  return (
    <>
      {phones.length > 1 && <div className={styles.phones} role="group" aria-label={t("alert.ask_phone")}>
        {phones.map((c) => <button key={c.id} type="button" data-help="alert-phone" aria-pressed={pick === c.id} dir="ltr"
          className={`${ui.chip} ${pick === c.id ? ui.on : ""}`} onClick={() => setPick(c.id)}>{c.phone}</button>)}
      </div>}
      <Button data-help="alert" onClick={() => onAnswer(false)}>{t("deny")}</Button>
      <Button variant="primary" data-help="alert" onClick={() => onAnswer(true, pick)}>{t(!named ? "alert.add_name" : pick === null ? "alert.add_phone" : "confirm")}</Button>
    </>
  );
}

/** One alert as a card: its icon, what happened, when, one line more, and its own answer buttons. */
function notice(t: T, lang: ReturnType<typeof useLanguage>["language"], a: Alert, named: boolean, onAnswer: (yes: boolean, idContact?: number | null) => void): Notice {
  if (a.kind === "ask") return { key: a.key, icon: Wallet, tone: "highlight", time: clock(a.ask.askedAt, lang),
    title: t("alert.ask", { name: a.ask.placeName, amount: money(a.ask.amount, a.ask.currency, lang) }),
    line: t(!named ? "alert.ask_line_noname" : a.phones.length ? "alert.ask_line" : "alert.ask_line_nophone"),
    actions: <AskActions t={t} phones={a.phones} named={named} onAnswer={onAnswer} /> };
  const title = a.kind === "debt" ? t("alert.debt", { name: a.debt.placeName, amount: money(a.debt.amount, a.debt.currency, lang) })
    : a.kind === "chat" ? t("alert.chat", { name: a.chat.nickname }) : a.kind === "chatok" ? t("alert.chatok", { name: a.chat.nickname })
    // the giver's table when their bill has one (GIFT WISH RULE step 4), else "Someone"
    : a.table ? t("alert.gift_table", { dish: word(a.product, lang), table: a.table }) : t("alert.gift", { dish: word(a.product, lang) });
  const line = a.kind === "debt" ? t("alert.debt_line") : a.kind === "gift" ? t("alert.gift_line")
    : a.chat.table ? t("alert.chat_line", { name: a.seat.name, table: a.chat.table }) : t("alert.chat_line_nt", { name: a.seat.name });
  const at = a.kind === "debt" ? a.debt.createdAt : a.kind === "gift" ? a.at : null;
  const actions = a.kind === "debt" ? <><Button data-help="alert" onClick={() => onAnswer(false)}>{t("deny")}</Button><Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("confirm")}</Button></>
    : a.kind === "chat" ? <><Button data-help="alert" onClick={() => onAnswer(false)}>{t("decline")}</Button><Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("accept")}</Button></>
    : a.kind === "chatok" ? <Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("open_chat")}</Button>
    : <Button variant="primary" data-help="alert" onClick={() => onAnswer(true)}>{t("see_table")}</Button>;
  return { key: a.key, icon: a.kind === "debt" ? Wallet : a.kind === "gift" ? Gift : MessageCircle, tone: a.kind === "debt" ? "highlight" : "accent",
    title, time: at ? clock(at, lang) : null, line, actions };
}
