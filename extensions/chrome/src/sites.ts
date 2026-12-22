import { domain, type Snapshot } from "./protocol.js";

export function allowedPage(address: string): string | null {
  if (!/^https?:\/\/[^/]/i.test(address) || /[\s\\]/.test(address)) return null;
  let url: URL;
  try {
    url = new URL(address);
  } catch {
    return null;
  }
  if (url.username || url.password || !domain(url.hostname)) return null;
  const path = url.pathname.replace(/\/$/, "") || "/";
  if (
    !url.port &&
    ["bilibili.com", "www.bilibili.com", "m.bilibili.com"].includes(
      url.hostname,
    ) &&
    /^\/video\/BV[A-Za-z0-9]+$/.test(path)
  )
    return "https://www.bilibili.com" + path;
  if (!url.port) {
    let video;
    if (
      ["www.youtube.com", "youtube.com", "m.youtube.com"].includes(
        url.hostname,
      ) &&
      path === "/watch"
    ) {
      const ids = url.searchParams.getAll("v");
      if (ids.length !== 1) return null;
      video = ids[0];
    } else if (url.hostname === "youtu.be" && path !== "/") {
      video = path.slice(1);
    }
    if (video !== undefined)
      return /^[A-Za-z0-9_-]+$/.test(video)
        ? "https://www.youtube.com/watch?v=" + video
        : null;
  }
  const query = url.search
    .slice(1)
    .split("&")
    .filter((item) => {
      const key = item.split("=", 1)[0].toLowerCase();
      return (
        item &&
        !key.startsWith("utm_") &&
        !["trackid", "spm_id_from", "fbclid", "gclid"].includes(key)
      );
    })
    .join("&");
  return url.origin + path + (query ? "?" + query : "");
}

export function websiteHost(address: string): string | null {
  try {
    const url = new URL(address);
    if (url.protocol !== "https:" && url.protocol !== "http:") return null;
    return url.hostname.replace(/\.$/, "");
  } catch {
    return null;
  }
}

export async function isRestricted(
  state: Snapshot | null,
  address: string,
  nowMs: number,
): Promise<boolean> {
  if (state?.type !== "state" || state.endMs <= nowMs) return false;
  const host = websiteHost(address);
  if (!host || state.grants[host] > nowMs) return false;
  const listed = state.domains.some(
    (domain) => host === domain || host.endsWith("." + domain),
  );
  if (state.mode === "block") return listed;
  if (listed) return false;
  if (!state.pageHashes?.length) return true;
  const page = allowedPage(address);
  if (!page) return true;
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(page),
  );
  const hash = Array.from(new Uint8Array(digest), (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("");
  return !state.pageHashes.includes(hash);
}
