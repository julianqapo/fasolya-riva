// apps/customer/app/account/account.view.desktop.tsx — Account on a large screen (Fresh): one centred column of grouped
// lists (the profile card, Choices, For orders, Your data); each row opens its window. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { accountHelp } from "./account.help.ts";
import { AccountBody, AccountWindows, type ViewProps } from "./account.sections.tsx";

export function AccountDesktop(p: ViewProps) {
  return (
    <CustomerShell t={p.t} rtl={p.rtl} layout="desktop" help={accountHelp} title={p.t("title")} subtitle={p.t("subtitle")} buttons={<Frame t={p.t} />}>
      <AccountBody {...p} />
      <AccountWindows {...p} />
    </CustomerShell>
  );
}
