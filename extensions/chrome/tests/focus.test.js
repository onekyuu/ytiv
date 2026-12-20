import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { setImmediate } from "node:timers/promises";

test("only the focused tab redirects, including after a focus race", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { state } = JSON.parse(
    await readFile("../../fixtures/chrome-protocol.json"),
  );
  const tab = { id: 3, active: true, windowId: 1, url: "https://youtube.com/" };
  let focused = false;
  let loseFocus = false;
  const redirects = [];
  const listener = () => ({
    addListener(fn) {
      this.emit = fn;
    },
  });
  const windowQueries = [];
  globalThis.chrome = {
    runtime: {
      getURL: (path) => "chrome-extension://test/" + path,
      getPlatformInfo: async () => ({ os: "linux" }),
      onMessage: listener(),
    },
    extension: { inIncognitoContext: false },
    storage: {
      session: {
        get: async () => ({ snapshot: { ...state, endMs: Date.now() + 60000 } }),
        set: async (items) => {
          if (loseFocus && items["blocked:3"]) focused = false;
        },
      },
    },
    alarms: { onAlarm: listener(), create: async () => {} },
    windows: {
      onFocusChanged: listener(),
      WINDOW_ID_NONE: -1,
      getLastFocused: async (options) => {
        windowQueries.push(options);
        return { id: 1, focused, tabs: options?.populate ? [{ ...tab }] : undefined };
      },
    },
    tabs: {
      onRemoved: listener(),
      onUpdated: listener(),
      onActivated: listener(),
      query: async ({ active, lastFocusedWindow }) =>
        active && lastFocusedWindow && tab.active ? [{ ...tab }] : [],
      update: async (id, change) => redirects.push([id, change.url]),
    },
  };
  t.after(() => delete globalThis.chrome);
  await import("../dist/worker.js");
  await setImmediate();
  assert.deepEqual(redirects, []);
  chrome.tabs.onUpdated.emit(tab.id, { status: "loading" }, tab);
  await setImmediate();
  assert.deepEqual(redirects, []);
  focused = true;
  tab.active = false;
  chrome.tabs.onUpdated.emit(tab.id, { url: tab.url }, tab);
  await setImmediate();
  assert.deepEqual(redirects, []);
  tab.active = true;
  loseFocus = true;
  chrome.tabs.onActivated.emit({ tabId: tab.id, windowId: tab.windowId });
  await setImmediate();
  assert.equal(focused, false);
  assert.deepEqual(redirects, []);
  loseFocus = false;
  focused = true;
  chrome.windows.onFocusChanged.emit(1);
  await setImmediate();
  assert.deepEqual(redirects, [[3, "chrome-extension://test/blocked.html"]]);
  assert.ok(windowQueries.every((options) => !options?.populate));
});
