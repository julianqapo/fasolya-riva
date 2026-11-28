// apps/customer/app/account/account.view.tablet.tsx — Account on a tablet (Fresh): one centred column of grouped
// lists (the profile card, Choices, For orders, Your data); each row opens its window. Props in, callbacks out.
import { CustomerShell } from "../customer-shell.tsx";
import { Frame } from "../frame.tsx";
import { accountHelp } from "./account.help.ts";
import { AccountBody, AccountWindows, type ViewProps } from "./account.sections.tsx";

export function AccountTablet(p: ViewProps) {
  return (
    <CustomerShell t={p.t} rtl={p.rtl} layout="tablet" help={accountHelp} title={p.t("title")} subtitle={p.t("subtitle")} buttons={<Frame t={p.t} />}>
      <AccountBody {...p} />
      <AccountWindows {...p} />
    </CustomerShell>
  );
}
