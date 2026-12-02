// apps/customer/app/contact.logic.ts — adding a phone number or a delivery address, the same on Account and in the order's
// "Phone for this order" / "Address for this order" windows: what is being typed, the city list (CITY LIST RULE: a city
// is picked from the list, 250ms after the last key, only while an address form is open), and saving it
// (add_my_contact / add_my_location through the account service). Why one hook: two copies of the form would drift
// apart (STRICT SCREEN RULES 28). A save that is refused throws its DbError; the caller shows it and keeps what was typed.
// Data only through useCustomerServices().
"use client";
import { useEffect, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError } from "@fasolya/services/errors";
import type { Address, City, Contact } from "@fasolya/services/customer";

/** `addressOpen`: an address form is on screen, so the city list is looked up while the customer types. */
export function useNewContact(addressOpen: boolean) {
  const { account } = useCustomerServices();
  const [phone, setPhone] = useState("");
  const [cityText, setCityText] = useState("");
  const [cities, setCities] = useState<City[]>([]);
  const [city, setCity] = useState<City | null>(null);
  const [street, setStreet] = useState("");
  const [unit, setUnit] = useState("");

  useEffect(() => {   // the city list, 250ms after the last key
    if (!addressOpen) return;
    const h = setTimeout(() => { account.cities(cityText).then(setCities, () => setCities([])); }, 250);
    return () => clearTimeout(h);
  }, [account, cityText, addressOpen]);

  return {
    phone, setPhone, cityText, setCityText, cities, city, setCity, street, setStreet, unit, setUnit,
    /** Saves the typed phone; answers the phones now saved, the new one among them. */
    savePhone: async (): Promise<Contact[]> => {
      if (!phone.trim()) throw new DbError("PHONE_REQUIRED");
      await account.addContact(phone); setPhone("");
      return account.contacts();
    },
    /** Saves the typed address; answers the addresses now saved, the new one among them. */
    saveAddress: async (): Promise<Address[]> => {
      if (!city || !street.trim()) throw new DbError("ADDRESS_REQUIRED");
      await account.addAddress(city.id, street, unit); setStreet(""); setUnit(""); setCity(null); setCityText("");
      return account.addresses();
    },
  };
}
export type NewContact = ReturnType<typeof useNewContact>;
