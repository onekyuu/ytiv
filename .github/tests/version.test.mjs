import assert from "node:assert/strict";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { versionFor } from "../scripts/version.mjs";

test("one ordered numeric version covers beta and final builds", () => {
  const beta = versionFor("v0.4.0-beta.7");
  const final = versionFor("v0.4.0");
  assert.deepEqual(beta, {
    release: "0.4.0-beta.7",
    base: "0.4.0",
    build: 7,
    numeric: "0.4.0.7",
    prerelease: true,
  });
  assert.equal(final.numeric, "0.4.0.9999");
  assert.equal(final.prerelease, false);
  assert.ok(versionFor("v0.4.0-beta.9998").build < final.build);
});

test("reject ambiguous, out of range or injectable tags", () => {
  for (const tag of [
    "v0.4",
    "v1.00.0",
    "1.2.3",
    "v1.0.0-beta.0",
    "v1.0.0-beta.9999",
    "v1.0.0-beta.02",
    "v65536.2.3",
    "v1.2.3/4",
    "v1.2.3\nBAD=1",
    "v1.2.3-rc.1",
  ]) {
    assert.throws(() => versionFor(tag), tag);
  }
});

test("the built Chrome manifest receives the release version without editing its source", async () => {
  const { mkdtempSync, mkdirSync, cpSync, readFileSync, rmSync } =
    await import("node:fs");
  const { tmpdir } = await import("node:os");
  const { join } = await import("node:path");
  const { execFileSync } = await import("node:child_process");
  const root = mkdtempSync(join(tmpdir(), "ytiv-version-"));
  try {
    const cwd = join(root, "extensions/chrome");
    mkdirSync(join(cwd, "dist"), { recursive: true });
    const source = new URL("../../extensions/chrome/", import.meta.url);
    for (const file of [
      "manifest.json",
      "popup.html",
      "blocked.html",
      "blocked.css",
    ]) {
      cpSync(new URL(file, source), join(cwd, file));
    }
    cpSync(
      new URL("../../apps/macos/Ytiv/Ytiv.icns", source),
      join(root, "apps/macos/Ytiv/Ytiv.icns"),
    );
    const original = readFileSync(join(cwd, "manifest.json"), "utf8");
    execFileSync(
      process.execPath,
      [fileURLToPath(new URL("scripts/copy-assets.js", source))],
      {
        cwd,
        env: { ...process.env, YTIV_NUMERIC: "1.2.3.7" },
      },
    );
    assert.equal(
      JSON.parse(readFileSync(join(cwd, "dist/manifest.json"))).version,
      "1.2.3.7",
    );
    assert.equal(readFileSync(join(cwd, "manifest.json"), "utf8"), original);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});
