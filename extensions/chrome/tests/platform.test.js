import assert from "node:assert/strict";
import test from "node:test";
import { checkConnection } from "../dist/handshake.js";

for (const [os, expected] of [
  ["win", "local.ytiv.windows"],
  ["mac", "local.ytiv.mac"],
  ["linux", null],
]) {
  test(`probe and live sync use the same host on ${os}`, async (t) => {
    const names = [];
    const sync = [];
    let accept;
    t.mock.method(globalThis, "setInterval", () => 1);
    globalThis.chrome = {
      extension: { isAllowedIncognitoAccess: (done) => done(false) },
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
    const native = await import(`../dist/native.js?${os}`);
    const connected = await checkConnection(async (name) => {
      names.push(name);
      return { type: "pong", client: "Ytiv" };
    });
    assert.equal(native.isConnected(), false);
    await native.connect(() => {});
    assert.deepEqual(names, expected ? [expected, expected] : []);
    assert.equal(connected, !!expected);
    if (!expected) return;
    assert.deepEqual(sync, [{ type: "sync", v: 1, incognito: false }]);
    accept({ type: "clear", v: 1, instance: "a", revision: 0 });
    assert.equal(native.isConnected(), true);
  });
}
