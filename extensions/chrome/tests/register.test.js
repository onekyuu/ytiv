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
  const run = (action, ...args) =>
    execFileSync(process.execPath, [
      "scripts/host.js",
      action,
      process.execPath,
      profile,
      ...args,
    ]);
  run("install");
  const manifest = JSON.parse(await readFile(file, "utf8"));
  assert.equal(manifest.path, process.execPath);
  assert.deepEqual(manifest.allowed_origins, [
    "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/",
  ]);
  run("install", "edge");
  const edge = join(
    profile,
    "NativeMessagingHosts",
    "local.ytiv.mac.edge.json",
  );
  assert.equal(
    JSON.parse(await readFile(edge, "utf8")).name,
    "local.ytiv.mac.edge",
  );
  run("remove", "edge");
  await assert.rejects(readFile(edge), { code: "ENOENT" });
  run("remove");
  await assert.rejects(readFile(file), { code: "ENOENT" });
});
