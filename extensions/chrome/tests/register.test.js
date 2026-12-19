import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";

test("register the exact extension for this host and clean up", async (t) => {
  const profile = await mkdtemp(join(tmpdir(), "ytiv test-"));
  t.after(() => rm(profile, { recursive: true, force: true }));
  const file = join(profile, "NativeMessagingHosts", "local.ytiv.mac.json");
  const run = (action) =>
    execFileSync(process.execPath, [
      "scripts/host.js",
      action,
      process.execPath,
      profile,
    ]);
  run("install");
  const manifest = JSON.parse(await readFile(file, "utf8"));
  assert.equal(manifest.path, process.execPath);
  assert.deepEqual(manifest.allowed_origins, [
    "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/",
  ]);
  run("remove");
  await assert.rejects(readFile(file), { code: "ENOENT" });
});
