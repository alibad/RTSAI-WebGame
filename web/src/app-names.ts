// The phone app's renames (app-names.json): in the app only, Red Alert's own characters and inventions get new names.
import names from "./app-names.json";

const escape = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const rules = names.renames.map((r) => [new RegExp(`\\b${escape(r.from)}\\b`, "g"), r.to] as const);

/** The text with the app's names. */
export function renameText(text: string): string {
  let out = text;
  for (const [from, to] of rules) out = out.replace(from, to);
  return out;
}

/** A copy of a JSON value with every string renamed. */
export function renameDeep<T>(value: T): T {
  return JSON.parse(JSON.stringify(value), (_key, v: unknown) => (typeof v === "string" ? renameText(v) : v)) as T;
}

export const APP_PROVENANCE = names.provenance;
