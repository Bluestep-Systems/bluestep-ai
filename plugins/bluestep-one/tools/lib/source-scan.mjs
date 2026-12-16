/**
 * Reads a component repo's source the way the build gates need it: comments out, strings,
 * template literals and regex literals kept (a call or a GraphQL document lives in a string).
 * Shared by `required.mjs` (gate 3b) and the direct-call scanner.
 *
 * A removed comment keeps its line breaks, so an index in the stripped text sits on the same line
 * as in the file.
 */

import { existsSync, readdirSync, statSync } from "node:fs";
import path from "node:path";

export const SOURCE_EXT = /\.(ts|tsx|js|jsx|mjs|cjs|mts|cts)$/;
const REGEX_BEFORE = /[(,=:[!&|?{};+\-*%<>~^]/;

/** The index just past the string or template literal that opens at `start`. A quoted string ends at its line's end at the latest. */
export function stringEnd(text, start) {
  const quote = text[start];
  let i = start + 1;
  while (i < text.length) {
    const c = text[i];
    if (c === "\\") i += 2;
    else if (c === quote) return i + 1;
    else if (c === "\n" && quote !== "`") return i;
    else i++;
  }
  return text.length;
}

/** The index just past the regex literal that opens at `start`. */
export function regexEnd(text, start) {
  let i = start + 1;
  let inClass = false;
  while (i < text.length && text[i] !== "\n") {
    const c = text[i];
    if (c === "\\") i += 2;
    else if (c === "[") (inClass = true), i++;
    else if (c === "]") (inClass = false), i++;
    else if (c === "/" && !inClass) {
      i++;
      while (i < text.length && /[a-z]/i.test(text[i])) i++;
      return i;
    }
    else i++;
  }
  return i;
}

/**
 * The pieces of a text, in order, as `{ type, start, end }`: "line-comment" (up to its line break,
 * not including it), "block-comment", "string" (a quoted string or template literal), "regex", or
 * "code" (runs of everything else).
 */
function pieces(text) {
  const out = [];
  let prev = "";
  let i = 0;
  let codeStart = -1;
  const flush = () => {
    if (codeStart >= 0) out.push({ type: "code", start: codeStart, end: i });
    codeStart = -1;
  };
  while (i < text.length) {
    const c = text[i];
    const next = text[i + 1];
    if (c === "/" && next === "/") {
      flush();
      const start = i;
      while (i < text.length && text[i] !== "\n") i++;
      out.push({ type: "line-comment", start, end: i });
    } else if (c === "/" && next === "*") {
      flush();
      const close = text.indexOf("*/", i + 2);
      const end = close < 0 ? text.length : close + 2;
      out.push({ type: "block-comment", start: i, end });
      i = end;
    } else if (c === '"' || c === "'" || c === "`" || (c === "/" && (prev === "" || REGEX_BEFORE.test(prev)))) {
      flush();
      const end = c === "/" ? regexEnd(text, i) : stringEnd(text, i);
      out.push({ type: c === "/" ? "regex" : "string", start: i, end });
      prev = c;
      i = end;
    } else {
      if (codeStart < 0) codeStart = i;
      if (!/\s/.test(c)) prev = c;
      i++;
    }
  }
  flush();
  return out;
}

/**
 * The text with every comment removed; strings, template literals and regex literals are kept. A
 * block comment becomes one space plus the line breaks it held; a line comment leaves its line
 * break.
 */
export function stripComments(text) {
  let out = "";
  for (const p of pieces(text)) {
    if (p.type === "block-comment") out += " " + text.slice(p.start, p.end).replace(/[^\n]/g, "");
    else if (p.type !== "line-comment") out += text.slice(p.start, p.end);
  }
  return out;
}

/**
 * Every quoted string and template literal outside comments, in order, as
 * `{ start, end, line, quote, body }`: `start` and `end` are indices in `text`, `line` counts from
 * 1, `body` is the text between the quotes (a template's `${…}` parts included).
 */
export function literals(text) {
  const out = [];
  let line = 1;
  let at = 0;
  for (const p of pieces(text)) {
    if (p.type !== "string") continue;
    for (; at < p.start; at++) if (text[at] === "\n") line++;
    const quote = text[p.start];
    const closed = p.end - p.start >= 2 && text[p.end - 1] === quote;
    out.push({ start: p.start, end: p.end, line, quote, body: text.slice(p.start + 1, closed ? p.end - 1 : p.end) });
  }
  return out;
}

/** Every source file under `dir` (by SOURCE_EXT), skipping `node_modules` and dot folders and files. */
export function walk(dir) {
  if (!existsSync(dir)) return [];
  const out = [];
  for (const name of readdirSync(dir)) {
    if (name === "node_modules" || name.startsWith(".")) continue;
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) out.push(...walk(full));
    else if (SOURCE_EXT.test(name)) out.push(full);
  }
  return out;
}
