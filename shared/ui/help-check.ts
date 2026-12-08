// shared/ui/help-check.ts — finds every button on a page and the help id it carries (data-help), by reading the page's
// view files as code (the TypeScript parser, not text search, so a multi-line button or an arrow in onClick never
// fools it). Used by help-check.test.ts: "every button on every screen must be explained" (ui-instructions.txt
// section 7; CLAUDE.md section 7).
import ts from "typescript";
import { panelHelp, sidebarHelp } from "./help.ts";

/** What counts as a button: a <button>, the shared <Button>, a link (<a href>), and anything else tapped (onClick). */
const BUTTON_TAGS = new Set(["button", "Button", "Switch", "Checkbox", "TileStrip", "TileAdd", "Choice", "ChipSelect"]);   // tapped like buttons: they need help too
/** The shared help entries a button may point to by name instead of by text. */
const NAMED: Record<string, string> = { "panelHelp.id": panelHelp.id, "sidebarHelp.id": sidebarHelp.id };

export type FoundButton = { tag: string; line: number; help: string | null; window: string | null; comp: string | null };
/** A window (<Modal>) in a file: its line and what it passes as help ("X.windows.name", "null", or null when it passes none). */
export type FoundWindow = { line: number; help: string | null };
/** A component used in a file (a capitalised tag), and the window it sits in, if any: shared parts draw their own buttons. */
export type FoundTag = { tag: string; window: string | null; comp: string | null };

/** The window a <Modal help={…}> is: "X.windows.name" when it names its window's help that way, else the text it passes. */
const windowName = (text: string | null) => text === null ? "<no help>" : (text.match(/(\w+)\.windows\.(\w+)/)?.slice(0, 1)[0] ?? text);

/** Every button in one .tsx file, with its help id (null = none, which the check refuses) and the window it is in
 *  (owner, 2026-12-08: a button inside a window is explained by that window's own "?", not by the page's). */
export function findButtons(source: string, fileName = "page.tsx"): FoundButton[] {
  return scan(source, fileName).buttons;
}

/** Buttons, windows and components of one .tsx file, read as code. */
export function scan(source: string, fileName = "page.tsx") {
  const file = ts.createSourceFile(fileName, source, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const buttons: FoundButton[] = [], windows: FoundWindow[] = [], tags: FoundTag[] = [];
  const attrsOf = (node: ts.JsxOpeningElement | ts.JsxSelfClosingElement) =>
    new Map(node.attributes.properties.filter(ts.isJsxAttribute).map((a) => [a.name.getText(file), a]));
  // the file's own part a node sits in (a top-level function or const with a capital name), so a part drawn only inside
  // windows has its buttons explained by those windows (help-check.test.ts: placesOf)
  const compOf = (node: ts.Node): string | null => {
    if (node.parent !== file) return null;
    if (ts.isFunctionDeclaration(node) && node.name && /^[A-Z]/.test(node.name.text)) return node.name.text;
    if (ts.isVariableStatement(node)) { const d = node.declarationList.declarations[0]; if (d && ts.isIdentifier(d.name) && /^[A-Z]/.test(d.name.text)) return d.name.text; }
    return null;
  };
  const visit = (node: ts.Node, win: string | null, comp: string | null) => {
    let inner = win;
    comp = compOf(node) ?? comp;
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      const open = ts.isJsxElement(node) ? node.openingElement : node;
      if (open.tagName.getText(file) === "Modal") {
        const h = attrsOf(open).get("help")?.initializer;
        const text = h && ts.isJsxExpression(h) && h.expression ? h.expression.getText(file) : null;
        windows.push({ line: file.getLineAndCharacterOfPosition(open.getStart(file)).line + 1, help: text });
        inner = windowName(text);
      }
    }
    if (ts.isJsxOpeningElement(node) || ts.isJsxSelfClosingElement(node)) {
      const tag = node.tagName.getText(file);
      const attrs = attrsOf(node);
      if (/^[A-Z]/.test(tag)) tags.push({ tag, window: tag === "Modal" ? win : inner, comp });
      // a file input is tapped too (it opens the device's photo picker): it needs its help like a button
      const fileInput = tag === "input" && /"file"/.test(attrs.get("type")?.initializer?.getText(file) ?? "");
      if (BUTTON_TAGS.has(tag) || (tag === "a" && attrs.has("href")) || attrs.has("onClick") || fileInput) {
        const help = attrs.get("data-help")?.initializer;
        let id: string | null = null;
        if (help && ts.isStringLiteral(help)) id = help.text;
        else if (help && ts.isJsxExpression(help) && help.expression) id = NAMED[help.expression.getText(file)] ?? `{${help.expression.getText(file)}}`;
        buttons.push({ tag, line: file.getLineAndCharacterOfPosition(node.getStart(file)).line + 1, help: id, window: inner, comp });
      }
    }
    ts.forEachChild(node, (c) => visit(c, inner, comp));
  };
  visit(file, null, null);
  return { buttons, windows, tags };
}
