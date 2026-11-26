// shared/ui/monogram.ts — the letters of the monogram badge, the image-free stand-in for a logo or avatar
// (ui-instructions.txt sections 1 and 2). "Riva Restaurant" → "RR"; one word → its first two letters; any script.
export function initials(name: string): string {
  const words = name.trim().split(/\s+/).filter(Boolean);
  const letters = words.length > 1 ? [words[0], words[1]].map((w) => [...w][0]) : [...(words[0] ?? "")].slice(0, 2);
  return letters.join("").toLocaleUpperCase();
}
