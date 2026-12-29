"use client";
// apps/staff/app/shop-pc-unsent.tsx — the UNSENT CHANGES screen (sql/RULES.md): on a shop PC that was switched off (a newer
// PC was approved, or GO BACK TO CLOUD), after a staff login, a screen over the app lists what people did here that never
// reached the cloud, so each item is entered again on the cloud address: the count, Print list, then one card per bill
// (its table, kind and opening time, with every line, payment and discount on it) or per other action, oldest first, each
// action in the same words as the Change history (shared/ui/log-words.ts) with who and when. Read only: this PC takes no
// save any more (SERVER_REPLACED), and it stays until the PC is emptied. The PC's stage comes from its own status
// (shop-pc-move.tsx: useShopPcStatus); the list from list_unsent_changes (LOG READ RULE: the owner and staff with
// view_reports see everyone's, others their own).
// Why: "switched off" alone does not say what was lost. Example: table 5's bill, a yogurt delivery and a cleaning expense
// were saved here after 07:30; with this list none is forgotten, and none is entered twice.
import { useEffect, useState } from "react";
import { usePathname } from "next/navigation";
import { AnimatePresence, m } from "motion/react";
import { Printer, Receipt, RotateCcw, ServerOff } from "lucide-react";
import { useServices } from "@fasolya/services/services";
import { errorCode, retryHelps } from "@fasolya/services/errors";
import type { UnsentCard, UnsentEntry } from "@fasolya/services/shop-pc";
import { businessZone } from "@fasolya/services/zone";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { useT, useLanguage } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import { HIDDEN_FIELD, fieldName, logValue, sentence } from "@fasolya/ui/log-words";
import { duration, easing } from "@fasolya/ui/motion";
import { APP_TYPE } from "../business-types/current.ts";
import { useSession } from "./session.tsx";
import { useShopPcStatus } from "./shop-pc-move.tsx";
import styles from "./shop-pc-unsent.module.css";

type T = ReturnType<typeof useT>;
const when = (d: Date, language: Language) => formatDateTime(d, language, businessZone(),
  { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
/** The codes the shared words explain; anything else is "Something went wrong" (and the console says which). */
const KNOWN = ["NO_PERMISSION", "STAFF_INACTIVE", "LOGIN_AGAIN", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED", "TIMEOUT", "SERVER_REPLACED"];
const fade = { initial: { opacity: 0 }, animate: { opacity: 1, transition: { duration: duration.base / 1000, ease: easing.out } },
  exit: { opacity: 0, transition: { duration: duration.fast / 1000, ease: easing.in } } };

/** A dish's name in the person's language, or the first one it has. */
const named = (names: Record<string, string> | null, language: Language) =>
  names ? (names[language] || Object.values(names).find((x) => x) || "") : "";

/** What changed, in words: the dish, then up to three fields ("Quantity: 2 · Amount: 11,500 IQD"). */
function detail(t: T, language: Language, e: UnsentEntry): string {
  const money = (n: number) => (e.currency ? formatMoney(n, e.currency.code, language) : formatNumber(n, language));
  const fields = Object.entries(e.details).filter(([k, v]) => !HIDDEN_FIELD(k) && v !== null && v !== "" && typeof v !== "object").slice(0, 3)
    .map(([k, v]) => `${fieldName(t, k)}: ${logValue(t, k, v, { money, base: money, time: (iso) => when(new Date(iso), language) })}`);
  return [named(e.product, language), ...fields].filter(Boolean).join(" · ");
}

/** A card's title: "Table 5 · opened 30 Nov, 07:30", "Takeaway · opened …", or the action itself. */
function title(t: T, language: Language, c: UnsentCard): string {
  if (!c.bill) return sentence(t, c.entries[0].action, c.entries[0].table);
  const where = c.bill.place !== null ? t("unsent.table", { n: formatNumber(c.bill.place, language) })
    : c.bill.orderType ? t(`value.${c.bill.orderType}`) : t("table.reservation");
  return c.bill.openedAt ? `${where} · ${t("unsent.opened", { time: when(c.bill.openedAt, language) })}` : where;
}

export function UnsentScreen() {
  const t = useT();
  const { language } = useLanguage();
  const touch = useLayoutClass() !== "desktop";
  const { shopPc } = useServices().db;
  const { session } = useSession();
  const pathname = usePathname();
  // never over the setup page itself: that is where the owner starts this PC again (TRYING HYBRID AGAIN)
  const onSetup = (pathname ?? "").startsWith("/setup");
  const show = useShopPcStatus()?.stage === "replaced" && !!session && !onSetup;
  const who = session ? `${session.idBusiness}:${session.idStaff}` : null;
  const [list, setList] = useState<{ total: number; cards: UnsentCard[] } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [tries, setTries] = useState(0);
  useEffect(() => {
    if (!show) { setList(null); setError(null); return; }
    let live = true;
    setList(null); setError(null);
    void shopPc.unsentChanges().then(
      (l) => { if (live) { setList(l); setError(null); } },
      (e) => {
        if (!live) return;
        const code = errorCode(e);
        if (!KNOWN.includes(code)) console.error("unsent changes:", code, e);
        setError(KNOWN.includes(code) ? code : "UNKNOWN");
      },
    );
    return () => { live = false; };
  }, [show, shopPc, who, tries]);
  const cloud = `${APP_TYPE}.fasolya.com`;
  return (
    <AnimatePresence>
      {show && (
        <m.div key="unsent" className={styles.veil} role="dialog" aria-labelledby="unsent-title" data-print-root {...fade}>
          <div className={styles.sheet}>
            <header className={styles.head}>
              <span className={styles.icon}><Icon icon={ServerOff} size={22} /></span>
              <div className={styles.headText}>
                <b id="unsent-title" className={styles.title}>{t("unsent.title")}</b>
                <span className={styles.sub}>{t("unsent.line", { address: cloud })}</span>
              </div>
              <div className={`${styles.acts} ${styles.noPrint}`}>
                {list && list.total > 0 && <Button touch={touch} data-help="unsent-print" onClick={() => window.print()}>
                  <Icon icon={Printer} size={16} />{t("unsent.print")}</Button>}
                {/* once every item is entered on the cloud: the setup page, where the owner starts this PC again */}
                <Button touch={touch} data-help="unsent-start-again" onClick={() => { window.location.href = "/setup/"; }}>
                  <Icon icon={RotateCcw} size={16} />{t("unsent.start_again")}</Button>
              </div>
            </header>
            {list && list.total > 0 && <p className={styles.count}>{t("unsent.count", { n: formatNumber(list.total, language) })}</p>}
            <div className={styles.list}>
              {error ? <div className={styles.error} role="alert"><span>{t(`error.${error}`)}</span>
                  {retryHelps(error) && <Button touch={touch} data-help="unsent-retry" onClick={() => { setError(null); setTries((n) => n + 1); }}>{t("try_again")}</Button>}</div>
                : !list ? [0, 1, 2].map((i) => <Skeleton key={i} height={92} radius={12} />)
                : list.total === 0 ? <p className={styles.none}>{t("unsent.none")}</p>
                : list.cards.map((c) => (
                  <section key={c.bill ? `b${c.bill.id}` : `g${c.entries[0].id}`} className={styles.card}>
                    <h3 className={styles.cardTitle}><Icon icon={Receipt} size={15} />{isolate(title(t, language, c))}</h3>
                    {c.entries.map((e) => (
                      <p key={e.id} className={styles.entry}>
                        <span className={styles.meta}>{when(e.at, language)} · {e.who.id === null ? t("system") : e.who.name || t("owner")}</span>
                        {/* a card of one action already says it in its title: only what changed under it */}
                        <span>{c.bill && <b>{sentence(t, e.action, e.table)}</b>}{c.bill && detail(t, language, e) && " · "}
                          {isolate(detail(t, language, e))}</span>
                      </p>
                    ))}
                  </section>
                ))}
            </div>
          </div>
        </m.div>
      )}
    </AnimatePresence>
  );
}
