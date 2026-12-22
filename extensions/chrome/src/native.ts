import { browserFields, nativeHost } from "./platform.js";
import { readSnapshot, validSnapshot, type Snapshot } from "./protocol.js";

const heartbeatMs = 1000;
const responseTimeoutMs = 4000;
let synced = false;
export function isConnected(): boolean {
  return synced;
}
let current: chrome.runtime.Port | undefined;
let pendingUnlock: ((accepted: boolean) => void) | undefined;
let retryMs = heartbeatMs;

export async function connect(apply: (snapshot: Snapshot) => void) {
  const host = await nativeHost().catch(() => undefined);
  if (current || host === null) return;
  if (!host) {
    setTimeout(() => connect(apply), retryMs);
    return;
  }
  const port = chrome.runtime.connectNative(host);
  current = port;
  let previous: Snapshot | undefined;
  let lastResponse = Date.now();
  const timer = setInterval(sync, heartbeatMs);

  function disconnect() {
    if (port !== current) return;
    current = undefined;
    synced = false;
    clearInterval(timer);
    pendingUnlock?.(false);
    port.disconnect();
    setTimeout(() => connect(apply), retryMs);
    retryMs = Math.min(5000, retryMs * 2);
  }

  function sync() {
    if (Date.now() - lastResponse >= responseTimeoutMs) return disconnect();
    chrome.extension.isAllowedIncognitoAccess((incognito) => {
      if (current !== port) return;
      try {
        port.postMessage({ type: "sync", v: 1, incognito, ...browserFields() });
      } catch {
        disconnect();
      }
    });
  }

  port.onDisconnect.addListener(() => {
    // Native host missing or desktop offline. Keep the last valid deadline while retrying.
    void chrome.runtime.lastError;
    disconnect();
  });
  port.onMessage.addListener((message: unknown) => {
    if (current !== port) return;
    if (
      typeof message === "object" &&
      message &&
      "type" in message &&
      message.type === "unlockResult"
    ) {
      pendingUnlock?.(
        "accepted" in message &&
          message.accepted === true &&
          "v" in message &&
          message.v === 1,
      );
      return;
    }
    // Repeated snapshots confirm liveness but cannot overwrite the current revision.
    if (
      previous &&
      validSnapshot(message) &&
      previous.instance === message.instance &&
      previous.revision === message.revision
    ) {
      lastResponse = Date.now();
      return;
    }
    const next = readSnapshot(message, previous);
    if (!next) return;
    synced = true;
    lastResponse = Date.now();
    retryMs = heartbeatMs;
    previous = next;
    apply(next);
  });
  sync();
}

export function requestUnlock(
  host: string,
  snapshot: Snapshot,
): Promise<boolean> {
  const port = current;
  if (!port || pendingUnlock) return Promise.resolve(false);
  return new Promise<boolean>((resolve) => {
    const timeout = setTimeout(() => pendingUnlock?.(false), responseTimeoutMs);
    pendingUnlock = (accepted) => {
      clearTimeout(timeout);
      pendingUnlock = undefined;
      resolve(accepted);
    };
    try {
      port.postMessage({
        v: 1,
        type: "unlock",
        ...browserFields(),
        instance: snapshot.instance,
        revision: snapshot.revision,
        host,
      });
    } catch {
      pendingUnlock(false);
    }
  });
}
