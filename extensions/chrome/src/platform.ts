export async function nativeHost(): Promise<string | null> {
  const { os } = await chrome.runtime.getPlatformInfo();
  if (os === "win") return "local.ytiv.windows";
  if (os === "mac") return "local.ytiv.mac";
  return null;
}
