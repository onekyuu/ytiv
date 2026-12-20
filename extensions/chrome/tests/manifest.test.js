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

test("extension and both pages use embedded Mac app icons", async () => {
  const icon = await readFile("../../apps/macos/Ytiv/Ytiv.icns");
  const manifest = JSON.parse(await readFile("dist/manifest.json", "utf8"));
  for (const size of [32, 64, 128]) {
    const file = manifest.icons?.[size];
    assert.equal(file, `icon-${size}.png`);
    const png = await readFile("dist/" + file);
    assert.equal(png.readUInt32BE(16), size);
    assert.equal(png.readUInt32BE(20), size);
    assert.ok(icon.includes(png));
  }
  assert.equal(manifest.action.default_icon[32], manifest.icons[32]);
  for (const file of ["popup.html", "blocked.html"]) {
    const page = await readFile("dist/" + file, "utf8");
    assert.match(page, /<img src="icon-128.png"/);
    assert.match(page, /rel="icon" href="icon-32.png"/);
  }
});
