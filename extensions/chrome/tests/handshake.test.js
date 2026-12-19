import assert from "node:assert/strict";
import test from "node:test";
import { checkConnection } from "../dist/handshake.js";

globalThis.chrome = {
  runtime: { getPlatformInfo: async () => ({ os: "mac" }) },
};

test("only a reply from the Ytiv app confirms the connection", async () => {
  const connected = await checkConnection(async (name, message) => {
    assert.equal(name, "local.ytiv.mac");
    assert.deepEqual(message, { type: "ping" });
    return { type: "pong", client: "Ytiv" };
  });
  assert.equal(connected, true);
});

test("unexpected or incomplete replies cannot show connected", async () => {
  for (const reply of [
    null,
    "pong",
    { type: "pong" },
    { type: "pong", client: "Other" },
  ]) {
    assert.equal(await checkConnection(async () => reply), false);
  }
});
