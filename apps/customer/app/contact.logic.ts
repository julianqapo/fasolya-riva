// apps/customer/app/contact.logic.ts — adding a phone number or a delivery address, the same on Account and in the order's
// "Phone for this order" / "Address for this order" windows: what is being typed, the city list (CITY LIST RULE: a city
// is picked from the list, 250ms after the last key, only while an address form is open), and saving it
// (add_my_contact / add_my_location through the account service). Why one hook: two copies of the form would drift
// apart (STRICT SCREEN RULES 28). A save that is refused throws its DbError; the caller shows it and keeps what was typed.
// Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import type { Address, City, Contact } from "@fasolya/services/customer";

/** `addressOpen`: an address form is on screen, so the city list is looked up while the customer types. */
export function useNewContact(addressOpen: boolean) {
  const { account } = useCustomerServices();
  const [phone, setPhone] = useState("");
  const [cityText, setCityText] = useState("");
  const [cities, setCities] = useState<City[]>([]);
  const [cityError, setCityError] = useState<string | null>(null);
  const [city, setCity] = useState<City | null>(null);
  const [street, setStreet] = useState("");
  const [unit, setUnit] = useState("");

  useEffect(() => {   // the city list, 250ms after the last key; cancelled if typing continues or the window closes
    if (!addressOpen || city) { setCityError(null); return; }
    let live = true;
    setCityError(null);
    const h = setTimeout(() => {
      account.cities(cityText).then(
        (list) => { if (live) { setCities(list); setCityError(null); } },
        (e) => { if (live) { setCities([]); const c = errorCode(e); setCityError(c === "OFFLINE" || c === "TIMEOUT" ? `error.${c}` : "error.UNKNOWN"); } },
      );
    }, 250);
    return () => { live = false; clearTimeout(h); };
  }, [account, cityText, addressOpen, city]);

  const reset = useCallback(() => {
    setPhone(""); setCityText(""); setCities([]); setCityError(null); setCity(null); setStreet(""); setUnit("");
  }, []);

  return {
    phone, setPhone, cityText, setCityText, cities, cityError, city, setCity, street, setStreet, unit, setUnit, reset,
    /** Saves the typed phone; answers the phones now saved (or null if reloading the list failed after saving). */
    savePhone: async (): Promise<Contact[] | null> => {
      if (!phone.trim()) throw new DbError("PHONE_REQUIRED");
      await account.addContact(phone); setPhone("");
      return account.contacts().catch(() => null);
    },
    /** Saves the typed address; answers the addresses now saved (or null if reloading the list failed after saving). */
    saveAddress: async (): Promise<Address[] | null> => {
      if (!city || !street.trim()) throw new DbError("ADDRESS_REQUIRED");
      await account.addAddress(city.id, street, unit); setStreet(""); setUnit(""); setCity(null); setCityText("");
      return account.addresses().catch(() => null);
    },
  };
}
export type NewContact = ReturnType<typeof useNewContact>;
