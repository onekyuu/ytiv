import assert from "node:assert/strict";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import {
  mkdir,
  mkdtemp,
  readFile,
  realpath,
  rm,
  writeFile,
} from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import test from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { chromium } from "playwright-core";

function expectHostOffline(app) {
  const ping = Buffer.from('{"type":"ping"}');
  const length = Buffer.alloc(4);
  length.writeUInt32LE(ping.length);
  const result = spawnSync(
    join(app, "Contents/Helpers/YtivHost"),
    ["chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"],
    { input: Buffer.concat([length, ping]), timeout: 4000 },
  );
  assert.ifError(result.error);
  assert.equal(
    result.stdout.length,
    0,
    "Another Ytiv instance is responding before launch",
  );
  assert.equal(result.status, 1);
}

async function waitForFile(path) {
  for (let attempt = 0; attempt < 100; attempt++) {
    try {
      return await readFile(path, "utf8");
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
      await delay(100);
    }
  }
  assert.fail("Installation did not create " + path);
}

test("a clean DMG install and replacement both register the embedded host and sync with Chrome", async () => {
  const version = JSON.parse(await readFile("manifest.json", "utf8")).version;
  const image = resolve(
    "../../apps/macos/build/distribution/Ytiv-" + version + ".dmg",
  );
  const root = await mkdtemp(join(tmpdir(), "ytiv distribution-"));
  const home = join(root, "home");
  const volume = join(root, "mount");
  const support = join(home, "Library/Application Support");
  const profile = join(support, "Google/Chrome");
  const app = join(home, "Applications/Ytiv.app");
  const extension = join(support, "Ytiv/ChromeExtension");
  const file = join(profile, "NativeMessagingHosts/local.ytiv.mac.json");
  const settings = join(support, "Ytiv/settings.json");
  const sample = JSON.stringify({ temporaryAccessMinutes: 5, profiles: [] });
  let mounted = false;
  try {
    await mkdir(join(home, "Applications"), { recursive: true });
    await mkdir(volume);
    execFileSync("hdiutil", [
      "attach",
      image,
      "-readonly",
      "-nobrowse",
      "-mountpoint",
      volume,
      "-quiet",
    ]);
    mounted = true;
    for (const round of ["install", "upgrade"]) {
      if (round === "upgrade") {
        await writeFile(settings, sample);
        await rm(join(extension, "worker.js"));
        await rm(file);
        await rm(app, { recursive: true });
      }
      execFileSync("ditto", [join(volume, "Ytiv.app"), app]);
      execFileSync("codesign", ["--verify", "--strict", "--deep", app]);
      expectHostOffline(app);
      const client = spawn(
        join(app, "Contents/MacOS/Ytiv"),
        ["-calendarScheduling", "NO"],
        {
          env: { ...process.env, HOME: home, CFFIXED_USER_HOME: home },
          stdio: "ignore",
        },
      );
      const exited = once(client, "exit");
      try {
        const registration = JSON.parse(await waitForFile(file));
        assert.equal(
          await realpath(registration.path),
          await realpath(join(app, "Contents/Helpers/YtivHost")),
        );
        assert.equal(
          JSON.parse(await waitForFile(join(extension, "manifest.json")))
            .version,
          version,
        );
        await waitForFile(join(extension, "worker.js"));
        if (round === "upgrade")
          assert.equal(await readFile(settings, "utf8"), sample);
        const browser = await chromium.launchPersistentContext(profile, {
          channel: "chromium",
          headless: true,
          executablePath:
            process.env.CHROME_FOR_TESTING || chromium.executablePath(),
          args: [
            "--host-resolver-rules=MAP * ~NOTFOUND",
            "--disable-extensions-except=" + extension,
            "--load-extension=" + extension,
          ],
        });
        try {
          const popup = browser.pages()[0];
          await popup.goto(
            "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/popup.html",
          );
          await popup.waitForFunction(
            async () =>
              (await chrome.runtime.sendMessage("connection")) === true,
            undefined,
            { timeout: 10000 },
          );
          await popup.getByRole("button", { name: "重新检查" }).click();
          await popup.getByText(/已连接到 Ytiv/).waitFor({ timeout: 5000 });
          // Prove that the app under test answered, even if another copy is running.
          client.kill();
          await exited;
          expectHostOffline(app);
          await popup.waitForFunction(
            async () =>
              (await chrome.runtime.sendMessage("connection")) === false,
            undefined,
            { timeout: 6500 },
          );
        } finally {
          await browser.close();
        }
      } finally {
        if (client.exitCode === null && !client.signalCode) client.kill();
        await exited;
      }
    }
  } finally {
    if (mounted) execFileSync("hdiutil", ["detach", volume, "-quiet"]);
    await rm(root, { recursive: true, force: true });
  }
});
