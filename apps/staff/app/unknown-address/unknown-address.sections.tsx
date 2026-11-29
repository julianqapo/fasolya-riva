// apps/staff/app/unknown-address/unknown-address.sections.tsx — the "Page not found" page's parts, the same in every
// layout; each view arranges them. Props in, callbacks out; no data access.
import { CircleAlert, Globe } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { unknownAddressHelp } from "./unknown-address.help.ts";
import type { ViewProps } from "./unknown-address.view.shared.ts";
import styles from "./unknown-address.module.css";

/** Fasolya's mark and name above the card: whose page this is. */
export function Brand({ t }: Pick<ViewProps, "t">) {
  return (
    <div className={styles.brand}>
      <span className={styles.mark}><AppLogo /></span>
      <p className={styles.brandTitle}>{t("brand")}</p>
    </div>
  );
}

/** The card (CLEAR HEADERS): its title and line over a hairline with the "?" at the end, the address that was typed
 *  (it fades in once read), what to check, and the way out to fasolya.com. `touch`: a 48px button on touch screens. */
export function NotFoundCard({ t, rtl, s, touch }: ViewProps & { touch: boolean }) {
  return (
    <section className={styles.card} aria-labelledby="unknown-address-title">
      <header className={styles.header}>
        <div className={styles.headerText}>
          <h1 id="unknown-address-title" className={styles.title}>{t("title")}</h1>
          <p className={styles.subtitle}>{t("subtitle")}</p>
        </div>
        <HelpButton help={unknownAddressHelp} t={t} rtl={rtl} />
      </header>
      <Reveal show={!!s.address}>
        <p className={styles.address} dir="ltr">{s.address}</p>
      </Reveal>
      <ul className={styles.facts}>
        <li><Icon icon={CircleAlert} size={18} />{t("check")}</li>
        <li><Icon icon={Globe} size={18} />{t("website.line")}</li>
      </ul>
      <div className={styles.actions}>
        <Button variant="primary" touch={touch} data-help="go-to-website" onClick={s.openWebsite}>{t("website")}</Button>
      </div>
    </section>
  );
}
