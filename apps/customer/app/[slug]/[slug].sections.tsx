// apps/customer/app/[slug]/[slug].sections.tsx — a place's page's own parts: what shows while it loads, for a link no
// place has, a closed place or a type not open in the app yet, and the pin star. Props in, callbacks out.
import { Store } from "lucide-react";
import type { Language } from "@fasolya/ui/i18n";
import { Empty, Loading, PageFailure, PinStar } from "../ui.tsx";
import type { Seat } from "@fasolya/services/customer";
import type { T } from "../customer-shell.tsx";
import type { PlacePageState } from "./[slug].logic.ts";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: PlacePageState; seat: Seat | null };

/** null when the menu can show; else the message in its place. */
export function Status({ t, s }: { t: T; s: PlacePageState }) {
  const p = s.o.place;
  if (s.o.loadError && !p) return <PageFailure text={t(s.o.loadError)} onRetry={s.o.retry} t={t} />;
  if (p === undefined) return <Loading t={t} />;
  if (p === null) return <Empty icon={Store} title={t("none.title")} line={t("none.line")} />;
  if (p.isClosed) return <Empty icon={Store} title={t("closed.title")} line={t("closed.line")} />;
  if (!s.supported) return <Empty icon={Store} title={t("soon.title")} line={t("soon.line")} />;
  return null;
}

export function Star({ t, s }: { t: T; s: PlacePageState }) {
  return <PinStar on={s.pinned} onPin={() => void s.pin()} t={t} />;
}
