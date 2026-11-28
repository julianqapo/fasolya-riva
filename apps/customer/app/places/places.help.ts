// apps/customer/app/places/places.help.ts — the help of Places and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../frame-help.ts";

export const placesHelp: PageHelp = {
  page: "places",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    { id: "search", title: "help.search.title", summary: "help.search.summary", steps: ["help.search.step.1"] },
    { id: "type", title: "help.type.title", summary: "help.type.summary", steps: ["help.type.step.1"] },
    { id: "near", title: "near", summary: "help.near.summary", steps: ["help.near.step.1"] },
    { id: "place", title: "help.place.title", summary: "help.place.summary", steps: ["help.place.step.1"] },
    { id: "pin", title: "pin", summary: "help.pin.summary", steps: ["help.pin.step.1"] },
    { id: "seat", title: "help.seat.title", summary: "help.seat.summary", steps: ["help.seat.step.1"] },
    { id: "order", title: "help.order.title", summary: "help.order.summary", steps: ["help.order.step.1"] },
    { id: "again", title: "help.again.title", summary: "help.again.summary", steps: ["help.again.step.1"] },
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    ...frameHelp,
  ],
};
