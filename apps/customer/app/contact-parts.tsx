// apps/customer/app/contact-parts.tsx — the fields for a new phone number and a new delivery address, drawn once and used on
// Account (its Phone numbers and Addresses windows) and in the order's "Phone for this order" / "Address for this order"
// windows (menu-parts.tsx), so both look and work the same (STRICT SCREEN RULES 28). The city is picked from the list,
// which opens only once the customer types (rule 25). Props in, callbacks out; no data access (contact.logic.ts holds
// the state). Their words: the app dictionary app/i18n/; choosing a city is plain, so it carries data-help="obvious" (help.ts: OBVIOUS).
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Input } from "@fasolya/ui/components/Input";
import type { Language } from "@fasolya/ui/i18n";
import type { NewContact } from "./contact.logic.ts";
import type { T } from "./customer-shell.tsx";
import { word } from "./format.ts";
import ui from "./ui.module.css";

type P = { t: T; c: NewContact };

export function PhoneFields({ t, c }: P) {
  return <Input touch label={t("new_phone")} inputMode="tel" dir="ltr" value={c.phone} onChange={(e) => c.setPhone(e.target.value)} />;
}

export function AddressFields({ t, lang, c }: P & { lang: Language }) {
  return (
    <>
      <Input touch label={t("city")} value={c.city ? word(c.city.name, lang) : c.cityText} onChange={(e) => { c.setCity(null); c.setCityText(e.target.value); }} />
      {/* the cities that match, only once the customer types (an open list before typing looked like a stuck dropdown),
          opening and closing smoothly (NOTHING POPS IN) */}
      <Reveal show={!c.city && c.cityText.trim() !== "" && c.cities.length > 0}>
        <div className={`${ui.inset} ${ui.cityList}`}>
          {c.cities.map((city) => (
            <button key={city.id} type="button" className={ui.row} data-help="obvious" onClick={() => c.setCity(city)}>
              <span className={ui.grow}>{word(city.name, lang)}</span><span className={ui.sub}>{word(city.province, lang)}</span>
            </button>
          ))}
        </div>
      </Reveal>
      <Reveal show={!c.city && !!c.cityError}><p className={ui.err} role="alert">{c.cityError ? t(c.cityError) : ""}</p></Reveal>
      <Input touch label={t("street")} value={c.street} maxLength={200} onChange={(e) => c.setStreet(e.target.value)} />
      <Input touch label={t("unit")} value={c.unit} maxLength={60} onChange={(e) => c.setUnit(e.target.value)} />
    </>
  );
}
