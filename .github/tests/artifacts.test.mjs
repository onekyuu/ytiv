import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { createHash } from "node:crypto";
import {
  mkdirSync,
  readdirSync,
  mkdtempSync,
  rmSync,
  writeFileSync,
  readFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import {
  stageNative,
  verifyChrome,
  verifyGoogleClient,
  collect,
} from "../scripts/artifacts.mjs";
import { versionFor } from "../scripts/version.mjs";

const version = versionFor("v1.2.3-beta.4");
const origin = { sha: "a".repeat(40), run: "123", version };
function folder(t) {
  const dir = mkdtempSync(join(tmpdir(), "ytiv-assets-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  return dir;
}

test("Google preflight rejects missing and unsafe release inputs without echoing them", () => {
  for (const platform of ["mac", "windows"]) {
    const verify = (id, release = "1.2.3") =>
      verifyGoogleClient(platform, release, id, id ? "synthetic-secret" : "");
    assert.throws(() => verify(""), /YTIV_GOOGLE_CLIENT_ID/);
    for (const value of [
      " ",
      "client-secret",
      "https://123-demo.apps.googleusercontent.com",
      "123-demo.apps.googleusercontent.com\n",
      "123-x;test.apps.googleusercontent.com",
    ])
      assert.throws(() => verify(value), {
        message: platform + ": missing or invalid YTIV_GOOGLE_CLIENT_ID",
      });
    verify("123-test.apps.googleusercontent.com");
    for (const bad of ["", "   ", "line\nbreak", '{"installed":{}}', "100-demo.apps.googleusercontent.com"]) {
      assert.throws(
        () => verifyGoogleClient(platform, "1.2.3", "123-test.apps.googleusercontent.com", bad),
        { message: platform + ": missing or invalid YTIV_GOOGLE_CLIENT_SECRET" },
      );
    }
    verify("", "1.2.3-beta.1");
    verify("", "");
  }
});

test("Windows checks the embedded Google ID, not a stray matching string", (t) => {
  const exe = join(folder(t), "Ytiv.Desktop.exe");
  const id = "123-windows.apps.googleusercontent.com";
  const secret = "synthetic-test-secret";
  const verify = () => verifyGoogleClient("windows", "1.2.3", id, secret, exe);
  writeFileSync(exe, id);
  assert.throws(verify, /YTIV_GOOGLE_CLIENT_ID/);
  const field = (key, value) => Buffer.concat([
    Buffer.from(key), Buffer.from([value.length]), Buffer.from(value),
  ]);
  const pack = (clientId, clientSecret) => writeFileSync(exe, Buffer.concat([
    field("YtivGoogleClientID", clientId),
    field("YtivGoogleClientSecret", clientSecret),
  ]));
  pack("123-macos.apps.googleusercontent.com", secret);
  assert.throws(verify, /YTIV_GOOGLE_CLIENT_ID/);
  pack(id, "wrong");
  assert.throws(verify, /YTIV_GOOGLE_CLIENT_SECRET/);
  pack(id, secret);
  verify();
});

test("packaged extension requires the shared identity, compiled worker, icons and version", (t) => {
  const dir = folder(t);
  const chrome = new URL("../../extensions/chrome/", import.meta.url);
  const manifest = JSON.parse(readFileSync(new URL("manifest.json", chrome)));
  manifest.version = version.numeric;
  for (const file of [
    "worker.js",
    "platform.js",
    "blocked.html",
    "popup.html",
    "icon-32.png",
    "icon-64.png",
    "icon-128.png",
  ]) {
    writeFileSync(join(dir, file), "asset");
  }
  const save = () =>
    writeFileSync(join(dir, "manifest.json"), JSON.stringify(manifest));
  save();
  verifyChrome(dir, version.numeric);
  assert.throws(() => verifyChrome(dir, "1.2.3.5"));
  const key = manifest.key;
  manifest.key = "other";
  save();
  assert.throws(() => verifyChrome(dir, version.numeric));
  manifest.key = key;
  save();
  rmSync(join(dir, "icon-64.png"));
  assert.throws(() => verifyChrome(dir, version.numeric));
});

test("reject missing or wrong checksum before staging a native package", (t) => {
  const dir = folder(t);
  writeFileSync(join(dir, "Ytiv-1.2.3.dmg"), "sample");
  const stage = () => stageNative("mac", dir, join(dir, "staged"), origin);
  assert.throws(stage);
  writeFileSync(join(dir, "Ytiv-1.2.3.dmg.sha256"), "invalid");
  assert.throws(stage);
});

test("Windows requires the real installer rather than the staging directory", (t) => {
  const dir = folder(t);
  writeFileSync(join(dir, "Ytiv.Desktop.exe"), "stage-only");
  assert.throws(() => stageNative("windows", dir, join(dir, "out"), origin));
  const name = "Ytiv-1.2.3-beta.4-win-x64.exe";
  writeFileSync(join(dir, name), "stage-only");
  writeFileSync(
    join(dir, name + ".sha256"),
    createHash("sha256").update("stage-only").digest("hex") + "  " + name,
  );
  assert.throws(() => stageNative("windows", dir, join(dir, "out"), origin));
});

function pair(t) {
  const dir = folder(t);
  for (const [platform, name] of [
    ["mac", "Ytiv-1.2.3.dmg"],
    ["windows", "Ytiv-1.2.3-beta.4-win-x64.exe"],
  ]) {
    const data = Buffer.alloc(1024);
    if (platform === "mac") data.write("koly", 512);
    else {
      data.write("MZ");
      data.writeUInt32LE(128, 60);
      data.write("PE", 128);
    }
    const digest = createHash("sha256").update(data).digest("hex");
    const hash = platform === "windows" ? digest.toUpperCase() : digest;
    writeFileSync(join(dir, name), data);
    writeFileSync(join(dir, name + ".sha256"), hash + "  " + name + "\n");
    stageNative(platform, dir, join(dir, "native-" + platform), origin);
  }
  return dir;
}

test("collect exactly four verified files from one commit and run", (t) => {
  const dir = pair(t);
  assert.equal(collect(dir, origin).length, 4);
  assert.throws(() => collect(dir, { ...origin, sha: "b".repeat(40) }));
  assert.throws(() => collect(dir, { ...origin, run: "124" }));
  assert.throws(() =>
    collect(dir, { ...origin, version: versionFor("v1.2.3") }),
  );
});

test("a missing or modified package fails the whole build", (t) => {
  const dir = pair(t);
  const path = join(dir, "native-mac/Ytiv-1.2.3-beta.4-macOS.dmg");
  writeFileSync(path, "edited");
  assert.throws(() => collect(dir, origin));
  rmSync(path);
  assert.throws(() => collect(dir, origin));
});

test("combine CLI isolates the four downloads from the existing packages tree", (t) => {
  const cwd = folder(t);
  const temp = folder(t);
  const output = join(temp, "step-output");
  mkdirSync(join(cwd, "packages", "FocusCore"), { recursive: true });
  const script = fileURLToPath(
    new URL("../scripts/artifacts.mjs", import.meta.url),
  );
  execFileSync(process.execPath, [script, "combine", pair(t)], {
    cwd,
    env: {
      ...process.env,
      RUNNER_TEMP: temp,
      GITHUB_OUTPUT: output,
      GITHUB_SHA: origin.sha,
      GITHUB_RUN_ID: origin.run,
      YTIV_TAG: "v" + version.release,
    },
  });
  const path = readFileSync(output, "utf8")
    .trim()
    .match(/^path=(.+)$/)[1];
  assert.deepEqual(readdirSync(path).sort(), [
    "Ytiv-1.2.3-beta.4-macOS.dmg",
    "Ytiv-1.2.3-beta.4-macOS.dmg.sha256",
    "Ytiv-1.2.3-beta.4-win-x64.exe",
    "Ytiv-1.2.3-beta.4-win-x64.exe.sha256",
  ]);
  assert.deepEqual(readdirSync(join(cwd, "packages")), ["FocusCore"]);
});
