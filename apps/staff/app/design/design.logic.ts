// apps/staff/app/design/design.logic.ts — the design page's state: which modal is open and where it was opened from
// (so the point of light starts at that button), the demo "Cannot be undone" that shows a loading button, and the switch
// and the choice to try. Nothing is saved. No JSX.
"use client";
import { useCallback, useState } from "react";

export type Opened = { from: DOMRect | null } | null;

export function useDesign() {
  const [modal, setModal] = useState<Opened>(null);
  const [subModal, setSubModal] = useState<Opened>(null);
  const [deleting, setDeleting] = useState(false);
  const [on, setOn] = useState(true);
  const [choice, setChoice] = useState("one");

  const openModal = useCallback((from: DOMRect | null) => setModal({ from }), []);
  const closeModal = useCallback(() => { setSubModal(null); setModal(null); }, []);
  const openSubModal = useCallback((from: DOMRect | null) => setSubModal({ from }), []);
  const closeSubModal = useCallback(() => setSubModal(null), []);
  // a pretend request: the button shows its spinner and stays disabled, so one tap = one request
  const pretendDelete = useCallback(() => { setDeleting(true); setTimeout(() => setDeleting(false), 1500); }, []);

  return { modal, subModal, deleting, on, setOn, choice, setChoice, openModal, closeModal, openSubModal, closeSubModal, pretendDelete };
}
export type DesignState = ReturnType<typeof useDesign>;
