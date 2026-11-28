// apps/customer/app/[slug]/join/[id]/[token]/[token].view.desktop.tsx — joining a table on a desktop: the frame and one short
// centred message. Props in, callbacks out.
import { CustomerShell } from "../../../../customer-shell.tsx";
import { Frame } from "../../../../frame.tsx";
import { joinHelp } from "./[token].help.ts";
import { JoinBody, type ViewProps } from "./[token].sections.tsx";

export function JoinDesktop({ t, rtl, s }: ViewProps) {
  return (
    <CustomerShell t={t} rtl={rtl} layout="desktop" help={joinHelp} title={t("title")} subtitle={t("subtitle")} buttons={<Frame t={t} />}>
      <JoinBody t={t} s={s} />
    </CustomerShell>
  );
}
