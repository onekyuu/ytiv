import { readSnapshot, type Snapshot } from "./protocol.js";
import { connect, isConnected, requestUnlock } from "./native.js";
import { isRestricted, websiteHost } from "./sites.js";

let state: Snapshot | null = null;
const tabPrefix = chrome.extension.inIncognitoContext ? "private:" : "blocked:";
const blockedPage = chrome.runtime.getURL("blocked.html");

// A navigation, timer and wake-up alarm may report the same tab together.
const checking = new Map<number, Promise<void>>();
function checkTab(id: number): Promise<void> {
  const previous = checking.get(id) ?? Promise.resolve();
  const work = previous
    .catch(() => undefined)
    .then(() => redirectIfNeeded(id))
    .finally(() => {
      if (checking.get(id) === work) checking.delete(id);
    });
  checking.set(id, work);
  return work;
}

async function focusedTab() {
  // Chrome still remembers its last window when another app has focus.
  const [window, [tab]] = await Promise.all([
    chrome.windows.getLastFocused(),
    chrome.tabs.query({ active: true, lastFocusedWindow: true }),
  ]);
  if (window.focused && window.id === tab?.windowId) return tab;
}

async function redirectIfNeeded(id: number) {
  await ready;
  const tab = await focusedTab();
  if (tab?.id !== id) return;
  const address = tab.pendingUrl || tab.url;
  const snapshot = state;
  if (
    !address ||
    snapshot?.type !== "state" ||
    !(await isRestricted(snapshot, address, Date.now()))
  )
    return;
  await chrome.storage.session.set({ [tabKey(id)]: address });
  const current = await focusedTab();
  if (
    current?.id !== id ||
    (current.pendingUrl || current.url) !== address ||
    snapshot !== state ||
    snapshot.endMs <= Date.now()
  )
    return;
  await chrome.tabs.update(id, { url: blockedPage });
}

chrome.tabs.onUpdated.addListener((id, change, tab) => {
  if (tab.active && (change.url || change.status === "loading")) {
    void checkTab(id).catch(() =>
      console.warn("Ytiv: tab unavailable during navigation"),
    );
  }
});

chrome.tabs.onActivated.addListener(({ tabId }) => {
  void checkTab(tabId).catch(() => console.warn("Ytiv: tab unavailable"));
});

async function checkFocusedTab() {
  const tab = await focusedTab();
  if (tab?.id !== undefined) await checkTab(tab.id);
}

chrome.windows.onFocusChanged.addListener((id) => {
  if (id !== chrome.windows.WINDOW_ID_NONE) refreshFocus();
});

let deadlineTimer: ReturnType<typeof setTimeout> | undefined;

const expiryAlarm = "ytiv-expiry";

function refreshFocus() {
  void checkFocusedTab().catch(() => console.warn("Ytiv: focus unavailable"));
}

function onDeadline() {
  clearTimeout(deadlineTimer);
  const now = Date.now();
  if (state?.type === "state") {
    if (state.endMs <= now) {
      // Retain the watermark so a replay cannot resurrect an expired session.
      state = {
        type: "clear",
        v: 1,
        instance: state.instance,
        revision: state.revision,
      };
    } else {
      const grants = Object.fromEntries(
        Object.entries(state.grants).filter(([, end]) => end > now),
      );
      state = { ...state, grants };
    }
  }
  if (state) {
    // Refresh open block pages too, even if a user never clicked Return during a grant.
    void chrome.storage.session
      .set({ snapshot: state })
      .catch(() => console.warn("Ytiv: unable to save rules"));
  }
  if (state?.type !== "state") {
    void chrome.alarms
      .clear(expiryAlarm)
      .catch(() => console.warn("Ytiv: alarm unavailable"));
    return;
  }
  const next = Math.min(state.endMs, ...Object.values(state.grants));
  // The timer handles short grants. The alarm wakes a suspended MV3 worker.
  void chrome.alarms
    .create(expiryAlarm, { when: next })
    .catch(() => console.warn("Ytiv: alarm unavailable"));
  deadlineTimer = setTimeout(onDeadline, Math.min(next - now, 2_147_483_647));
  refreshFocus();
}

async function restore() {
  const saved = await chrome.storage.session.get("snapshot").catch(() => null);
  state = readSnapshot(saved?.snapshot);
  onDeadline();
  connect((next) => {
    if (state?.instance === next.instance && state.revision >= next.revision)
      return;
    state = next;
    onDeadline();
  });
}

const ready = restore();
chrome.alarms.onAlarm.addListener((alarm) => {
  if (alarm.name !== expiryAlarm) return;
  void ready.then(() => {
    if (state?.type !== "state") return;
    // A running worker may already have processed this alarm using its timer.
    const next = Math.min(state.endMs, ...Object.values(state.grants));
    if (next <= Date.now()) onDeadline();
  });
});

function tabKey(id: number) {
  return tabPrefix + id;
}

chrome.tabs.onRemoved.addListener((id) => {
  void chrome.storage.session
    .remove(tabKey(id))
    .catch(() => console.warn("Ytiv: tab cleanup failed"));
});

async function handlePage(id: number, action: string) {
  await ready;
  const key = tabKey(id);
  const address: unknown = (await chrome.storage.session.get(key))[key];
  if (typeof address !== "string") return null;
  const host = websiteHost(address);
  const snapshot = state;
  const restricted = await isRestricted(snapshot, address, Date.now());
  const tab = await chrome.tabs.get(id);
  if (
    !host ||
    (tab.pendingUrl || tab.url) !== blockedPage ||
    snapshot !== state
  )
    return null;
  if (action === "return" && !restricted) {
    await chrome.tabs.update(id, { url: address });
    return { returned: true };
  }
  if (restricted && snapshot?.type === "state") {
    const accepted =
      action === "unlock" && (await requestUnlock(host, snapshot));
    return {
      host,
      restricted,
      name: snapshot.name,
      endMs: snapshot.endMs,
      accepted,
    };
  }
  return { host, restricted };
}

chrome.runtime.onMessage.addListener((action: unknown, sender, respond) => {
  if (
    action === "connection" &&
    sender.url === chrome.runtime.getURL("popup.html")
  ) {
    respond(isConnected());
    return false;
  }
  if (
    sender.url !== blockedPage ||
    sender.tab?.id === undefined ||
    (action !== "status" && action !== "return" && action !== "unlock")
  )
    return false;
  handlePage(sender.tab.id, action).then(respond, () => respond(null));
  return true;
});
