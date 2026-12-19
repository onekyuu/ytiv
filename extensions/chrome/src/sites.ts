import type { Snapshot } from "./protocol.js";

export function websiteHost(address: string): string | null {
  try {
    const url = new URL(address);
    if (url.protocol !== "https:" && url.protocol !== "http:") return null;
    return url.hostname.replace(/\.$/, "");
  } catch {
    return null;
  }
}

export function isRestricted(
  state: Snapshot | null,
  address: string,
  nowMs: number,
): boolean {
  if (state?.type !== "state" || state.endMs <= nowMs) return false;
  const host = websiteHost(address);
  if (!host || state.grants[host] > nowMs) return false;
  const listed = state.domains.some(
    (domain) => host === domain || host.endsWith("." + domain),
  );
  return state.mode === "allow" ? !listed : state.mode === "block" && listed;
}
