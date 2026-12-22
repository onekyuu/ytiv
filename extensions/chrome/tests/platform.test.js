import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
const { edgeSync } = JSON.parse(
  readFileSync(
    new URL("../../../fixtures/chrome-protocol.json", import.meta.url),
  ),
);
import { checkConnection } from "../dist/handshake.js";

for (const [os, expected, edge = false] of [
  ["win", "local.ytiv.windows"],
  ["mac", "local.ytiv.mac"],
  ["linux", null],
  ["mac", "local.ytiv.mac.edge", true],
  ["win", "local.ytiv.windows.edge", true],
]) {
  test(`probe and live sync use the same host on ${os} (${edge ? "Edge" : "Chrome"})`, async (t) => {
    if (edge)
      t.mock.getter(
        navigator,
        "userAgent",
        () => "Chrome/159 Safari/537.36 Edg/159.0",
      );
    const names = [];
    const sync = [];
    let accept;
    t.mock.method(globalThis, "setInterval", () => 1);
    globalThis.chrome = {
      extension: { isAllowedIncognitoAccess: (done) => done(edge) },
      runtime: {
        getPlatformInfo: async () => ({ os }),
        connectNative: (name) => {
          names.push(name);
          return {
            onMessage: { addListener: (fn) => (accept = fn) },
            onDisconnect: { addListener() {} },
            postMessage: (message) => sync.push(message),
          };
        },
      },
    };
    t.after(() => delete globalThis.chrome);
    const native = await import(`../dist/native.js?${os}${edge}`);
    const connected = await checkConnection(async (name, request) => {
      assert.deepEqual(
        request,
        edge ? { type: "ping", browser: "edge" } : { type: "ping" },
      );
      names.push(name);
      return { type: "pong", client: "Ytiv" };
    });
    assert.equal(native.isConnected(), false);
    await native.connect(() => {});
    assert.deepEqual(names, expected ? [expected, expected] : []);
    assert.equal(connected, !!expected);
    if (!expected) return;
    assert.deepEqual(
      sync,
      edge ? [edgeSync] : [{ type: "sync", v: 1, incognito: false }],
    );
    accept({ type: "clear", v: 1, instance: "a", revision: 0 });
    assert.equal(native.isConnected(), true);
  });
}
