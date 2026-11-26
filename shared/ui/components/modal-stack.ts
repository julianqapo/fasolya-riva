// shared/ui/components/modal-stack.ts — which modals are open, in order (ui-instructions.txt section 5, Sub-modals):
// only the top one answers Escape and keeps focus; the ones under it move back; the page stops scrolling while any
// is open. A tiny store so every Modal sees the same list without a provider.
type Listener = () => void;
let stack: string[] = [];
const listeners = new Set<Listener>();
const emit = () => listeners.forEach((l) => l());

export const modalStack = {
  push(id: string) { stack = [...stack.filter((x) => x !== id), id]; emit(); },
  remove(id: string) { stack = stack.filter((x) => x !== id); emit(); },
  isTop(id: string) { return stack[stack.length - 1] === id; },
  size() { return stack.length; },
  snapshot() { return stack; },
  subscribe(l: Listener) { listeners.add(l); return () => { listeners.delete(l); }; },
};
