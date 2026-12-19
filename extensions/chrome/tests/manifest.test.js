import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

test("the built MV3 popup script is available", async () => {
  const manifest = JSON.parse(await readFile("dist/manifest.json", "utf8"));
  assert.equal(manifest.manifest_version, 3);
  const script = await readFile("dist/popup.js", "utf8");
  assert.ok(script.length > 0);
});

test("the worker only requests the required tab and messaging permissions and has a stable host identity", async () => {
  const { createHash } = await import("node:crypto");
  const manifest = JSON.parse(await readFile("dist/manifest.json", "utf8"));
  assert.deepEqual(manifest.permissions, [
    "nativeMessaging",
    "tabs",
    "storage",
    "alarms",
  ]);
  assert.equal(manifest.incognito, "split");
  assert.equal(manifest.background.service_worker, "worker.js");
  assert.equal(manifest.host_permissions, undefined);
  const id = createHash("sha256")
    .update(Buffer.from(manifest.key, "base64"))
    .digest("hex")
    .slice(0, 32)
    .replace(/./g, (digit) => String.fromCharCode(97 + parseInt(digit, 16)));
  assert.equal(id, "kkjebfhpdhgdkgkfkbekpjmmgdfheonn");
  const popup = await readFile("dist/" + manifest.action.default_popup, "utf8");
  assert.match(popup, /src="popup.js"/);
});
