export function isEdge(): boolean {
  return /\bEdg\//.test(navigator.userAgent);
}

export function browserFields(): { browser?: "edge" } {
  return isEdge() ? { browser: "edge" } : {};
}

export async function nativeHost(): Promise<string | null> {
  const { os } = await chrome.runtime.getPlatformInfo();
  if (os !== "win" && os !== "mac") return null;
  const host = os === "win" ? "local.ytiv.windows" : "local.ytiv.mac";
  return isEdge() ? host + ".edge" : host;
}
