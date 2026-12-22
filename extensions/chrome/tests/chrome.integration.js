import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import {
  copyFile,
  cp,
  mkdtemp,
  readFile,
  rename,
  rm,
  writeFile,
} from "node:fs/promises";
import { tmpdir } from "node:os";
import { once } from "node:events";
import { join, resolve } from "node:path";
import test from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { chromium } from "playwright-core";

const extension = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/";
const edge = process.env.YTIV_TEST_EDGE === "1";
const blocked = extension + "blocked.html";
const { state, clear, pageState } = JSON.parse(
  await readFile("../../fixtures/chrome-protocol.json"),
);
const address = "https://www.youtube.com/watch?v=123#part";

async function setup(t, initial = state, nativeHost, useEdge = edge) {
  const sandbox = await mkdtemp(join(tmpdir(), "ytiv-chrome-"));
  let context;
  t.after(async () => {
    await context?.close();
    await rm(sandbox, { recursive: true, force: true, maxRetries: 3 });
  });
  const isolated = process.env.YTIV_TEST_PORT === "1";
  const profile = isolated ? join(sandbox, "extension") : sandbox;
  if (isolated) {
    assert.equal(nativeHost, undefined);
    await cp("dist", profile, { recursive: true });
    await copyFile("tests/port-fixture.js", join(profile, "port-fixture.js"));
    await writeFile(
      join(profile, "worker.js"),
      'import "./port-fixture.js";\n' + (await readFile("dist/worker.js", "utf8")),
    );
  }

  const host = join(profile, nativeHost ? "YtivHost" : "fixture.cjs");
  if (nativeHost) await copyFile(nativeHost, host);
  if (!nativeHost && !isolated)
    await writeFile(
      host,
      "#!" +
        process.execPath +
        "\n" +
        (await readFile("tests/native-fixture.cjs", "utf8")),
      { mode: 0o700 },
    );
  if (!isolated)
    execFileSync(process.execPath, ["scripts/host.js", "install", host, profile, useEdge ? "edge" : "chrome"]);
  async function publish(reply) {
    const snapshot =
      reply.type === "state"
        ? {
            ...reply,
            endMs:
              reply.endMs === state.endMs ? Date.now() + 120000 : reply.endMs,
          }
        : reply;
    await writeFile(join(profile, "next"), JSON.stringify(snapshot));
    await rename(join(profile, "next"), join(profile, "reply"));
  }
  await publish(initial);
  const root = isolated ? profile : resolve("dist");
  const userData = isolated ? join(sandbox, "browser") : profile;
  context = await chromium.launchPersistentContext(userData, {
    channel: "chromium",
    headless: process.env.YTIV_HEADED !== "1",
    executablePath: (useEdge && process.env.YTIV_EDGE_EXE) || process.env.CHROME_FOR_TESTING || chromium.executablePath(),
    args: [
      "--host-resolver-rules=MAP * ~NOTFOUND",
      "--disable-extensions-except=" + root,
      "--load-extension=" + root,
      "--autoplay-policy=no-user-gesture-required",
    ],
  });
  context.setDefaultTimeout(5000);
  await context.route(/^https?:/, (route) =>
    route.fulfill({
      contentType: "text/html",
      body:
        route.request().resourceType() === "document" &&
        route.request().url().includes("/embed/")
          ? "<a>embedded</a>"
          : '<title>fixture</title><a href="' +
            address +
            '">video</a><iframe src="https://www.youtube.com/embed/test"></iframe>',
    }),
  );
  const page = context.pages()[0];
  return { context, page, profile, publish };
}

test("page allowlist rechecks same-tab navigation and manual return", async (t) => {
  const { page, publish } = await setup(t, pageState);
  const lesson = "https://www.bilibili.com/video/BV1AbC2De3Fg/?trackid=demo";
  await page.goto("https://www.bilibili.com/");
  await page.waitForURL(blocked);
  await page.goto(lesson);
  await page.getByRole("link", { name: "video" }).waitFor();
  await page.evaluate(() => history.pushState({}, "", "?p=2"));
  await delay(350);
  assert.equal(page.url(), lesson.replace("trackid=demo", "p=2"));
  await page.evaluate(() => history.pushState({}, "", "/video/BV1AbC2De3Fh/"));
  await page.waitForURL(blocked);
  await publish({ ...pageState, domains: ["bilibili.com"], revision: 2 });
  const back = page.getByRole("button", { name: "返回原网站" });
  await back.waitFor();
  assert.equal(page.url(), blocked);
  await back.click();
  await page.waitForURL("https://www.bilibili.com/video/BV1AbC2De3Fh/");
});

test("top-level visits and external links are redirected without breaking embeds", async (t) => {
  const { page } = await setup(t);
  await page.goto("https://chatgpt.com/");
  await page.frameLocator("iframe").locator("a").first().waitFor();
  await page.getByRole("link", { name: "video" }).click();
  await page.waitForURL(blocked);
  await page.reload();
  await page.waitForURL(blocked);
  await page.goBack({ waitUntil: "commit" }).catch((error) => {
    if (!error.message.includes("ERR_ABORTED")) throw error;
  });
  await page.waitForURL(blocked);
  await page.goto("https://music.youtube.com/");
  await page.waitForURL(blocked);
});

test("a policy switch preserves background playback until window focus", async (t) => {
  const { page, context, publish } = await setup(t, { ...clear, revision: 0 });
  await page.goto("https://chatgpt.com/");
  const video = await context.newPage();
  await video.goto(address);
  await video.evaluate(async () => {
    const canvas = document.createElement("canvas");
    const player = document.body.appendChild(document.createElement("video"));
    player.srcObject = canvas.captureStream(25);
    let x = 0;
    setInterval(() => canvas.getContext("2d").fillRect(x++, 1, 2, 2), 40);
    canvas.getContext("2d").fillRect(0, 0, 80, 80);
    await player.play();
  });
  const worker =
    context.serviceWorkers()[0] ??
    (await context.waitForEvent("serviceworker"));
  const opened = context.waitForEvent("page");
  await worker.evaluate(() => chrome.windows.create({ url: "about:blank" }));
  const other = await opened;
  await other.goto("https://www.bilibili.com/");
  assert.equal(
    await video.evaluate(() => document.querySelector("video").paused),
    false,
  );
  const player = await video.locator("video").elementHandle();
  await video.waitForFunction(
    () => document.querySelector("video").currentTime > 0.15,
  );
  await publish({ ...state, mode: "allow", domains: ["chatgpt.com"] });
  await other.waitForURL(blocked);
  assert.equal(video.url(), address);
  const position = await player.evaluate((el) => el.currentTime);
  await video.waitForFunction(
    (start) => document.querySelector("video").currentTime > start + 0.1,
    position,
  );
  if (process.env.YTIV_HEADED === "1") {
    await worker.evaluate(async () => {
      const [tab] = await chrome.tabs.query({ url: "https://www.youtube.com/*" });
      await chrome.windows.update(tab.windowId, { focused: true });
    });
  } else {
    // Headless Chrome has no desktop window activation. Select the video explicitly.
    await other.close();
    await page.bringToFront();
    await video.bringToFront();
  }
  await video.waitForURL(blocked);
  await assert.rejects(
    player.evaluate((el) => el.currentTime),
    /destroyed|disposed|context|navigation/i,
  );
  assert.equal(page.url(), "https://chatgpt.com/");
  assert.equal(await video.locator("video").count(), 0);
  assert.equal(context.pages().length, process.env.YTIV_HEADED === "1" ? 3 : 2);
});

test("background navigation waits for activation and foreground grants expire", async (t) => {
  const { page, context, publish } = await setup(t);
  const front = await context.newPage();
  await front.goto("https://chatgpt.com/");
  await page.goto(address);
  await front.goto("https://music.youtube.com/");
  await front.waitForURL(blocked);
  assert.equal(page.url(), address);
  await page.bringToFront();
  await page.waitForURL(blocked);
  await publish({
    ...state,
    revision: 2,
    grants: { "www.youtube.com": Date.now() + 3500 },
  });
  await page.getByRole("button", { name: "返回原网站" }).click();
  await page.waitForURL(address);
  await page.waitForURL(blocked);
});

test("return stays locked across modes and restores only the clicked tab", async (t) => {
  const { context, page, publish } = await setup(t);
  await page.goto(address);
  await page.waitForURL(blocked);
  await page.getByText("www.youtube.com", { exact: true }).waitFor();
  await page.getByText("面试", { exact: true }).waitFor();
  assert.equal(
    (await page.locator("header").textContent()).trim(),
    "Your Time is Valuable",
  );
  assert.equal(await page.title(), "此网站暂时受限 · Your Time is Valuable");
  assert.ok(await page.locator("time").getAttribute("datetime"));
  const back = page.getByRole("button", { name: "返回原网站" });
  assert.equal(await back.isVisible(), false);
  const closed = await context.newPage();
  await closed.goto("https://youtube.com/other");
  await closed.waitForURL(blocked);
  await closed.close();
  await publish({ ...state, revision: 2, name: "学习" });
  await page.getByText("学习", { exact: true }).waitFor();
  assert.equal(await back.isVisible(), false);
  await publish({ ...clear, revision: 3 });
  await back.waitFor();
  assert.equal(await page.title(), "可以返回了 · Your Time is Valuable");
  assert.equal(page.url(), blocked);
  await back.click();
  await page.waitForURL(address);
  assert.equal(context.pages().length, 1);
});

test("unlock sends only this hostname, and expiry rechecks the open tab", async (t) => {
  const { page, context, profile, publish } = await setup(t);
  await page.goto(address);
  await page.waitForURL(blocked);
  await page.getByRole("button", { name: "申请临时放行" }).click();
  await page.getByText(/请在 Your Time is Valuable/).waitFor();
  const requests = process.env.YTIV_TEST_PORT === "1"
    ? await context.serviceWorkers()[0].evaluate(() => globalThis.testRequests)
    : (await readFile(join(profile, "requests"), "utf8"))
        .trim()
        .split("\n")
        .map(JSON.parse);
  const samples = JSON.parse(
    await readFile("../../fixtures/chrome-protocol.json"),
  );
  assert.deepEqual(
    requests.find((request) => request.type === "unlock"),
    edge ? { ...samples.unlock, browser: "edge" } : samples.unlock,
  );
  await publish({
    ...state,
    revision: 2,
    grants: { "www.youtube.com": Date.now() + 4000 },
  });
  await page.getByRole("button", { name: "返回原网站" }).click();
  await page.waitForURL(address);
  const sibling = await context.newPage();
  await sibling.goto("https://music.youtube.com/");
  await sibling.waitForURL(blocked);
  await sibling.waitForFunction(async () => {
    const { snapshot } = await chrome.storage.session.get("snapshot");
    return !snapshot.grants["www.youtube.com"];
  });
  assert.equal(page.url(), address);
  await page.bringToFront();
  await page.waitForURL(blocked);
});

if (process.env.YTIV_TEST_CHROME === "1") {
  test("real native host opens a pinned Mac sheet and returns the grant", async (t) => {
    const host = resolve(
      "../../apps/macos/build/Build/Products/Debug/YtivHost",
    );
    const { page } = await setup(t, state, host);
    await page.goto(address);
    await page.waitForURL(blocked, { timeout: 14000 });
    await page.getByRole("button", { name: "申请临时放行" }).click();
    await page.getByText(/请在 Your Time is Valuable/).waitFor();
    await page
      .getByRole("button", { name: "返回原网站" })
      .click({ timeout: 45000 });
    await page.waitForURL(address);
  });
}

test("reconnect accepts the new Mac's complete snapshot even at revision zero", async (t) => {
  const { page, profile, publish } = await setup(t);
  await page.goto(address);
  await page.waitForURL(blocked);
  await rm(join(profile, "reply"));
  await delay(1600);
  assert.equal(
    await page.getByRole("button", { name: "返回原网站" }).isVisible(),
    false,
  );
  await publish({ ...clear, instance: "client-B", revision: 0 });
  await page
    .getByRole("button", { name: "返回原网站" })
    .waitFor({ timeout: 7500 });
  assert.equal(page.url(), blocked);
});

test("offline worker wakes with the saved rules and releases at the original deadline", async (t) => {
  const { page, context, profile } = await setup(t, {
    ...state,
    endMs: Date.now() + 7000,
  });
  await page.goto(address);
  await page.waitForURL(blocked);
  await rm(join(profile, "reply"));
  const worker = context.serviceWorkers()[0];
  const cdp = await context.newCDPSession(page);
  const { targetInfos } = await cdp.send("Target.getTargets");
  const target = targetInfos.find(
    (target) => target.type === "service_worker" && target.url === worker.url(),
  );
  await worker.evaluate(() => {
    globalThis.testInstance = "first";
  });
  await cdp.send("Target.closeTarget", { targetId: target.targetId });
  await delay(350);
  const second = await context.newPage();
  await second.goto("https://music.youtube.com/");
  await delay(300);
  const restarted =
    context.serviceWorkers()[0] ??
    (await context.waitForEvent("serviceworker"));
  assert.equal(
    await restarted.evaluate(() => globalThis.testInstance),
    undefined,
  );
  await second.waitForURL(blocked, { timeout: 2500 });
  const back = page.getByRole("button", { name: "返回原网站" });
  assert.equal(await back.isVisible(), false);
  await back.waitFor({ timeout: 8500 });
  assert.equal(page.url(), blocked);
  await back.click();
  await page.waitForURL(address);
});

if (process.env.YTIV_TEST_EXIT === "1") {
  test("Mac exit keeps restrictions until the original deadline", async (t) => {
    const products = resolve("../../apps/macos/build/Build/Products/Debug");
    const folder = await mkdtemp(join(tmpdir(), "ytiv-quit-"));
    const mode = {
      id: "2524AD1A-A669-4CFA-B226-98E95D06DEE5",
      name: "退出测试",
      tags: ["#test"],
      calendars: [],
      isEnabled: true,
      applicationMode: "unrestricted",
      appIDs: [],
      websiteMode: "block",
      domains: ["youtube.com"],
    };
    await writeFile(
      join(folder, "settings.json"),
      JSON.stringify({ profiles: [mode], temporaryAccessMinutes: 3 }),
    );
    const app = spawn(join(products, "Ytiv.app/Contents/MacOS/Ytiv"), [], {
      env: {
        ...process.env,
        YTIV_UI_TEST_DIRECTORY: folder,
        YTIV_UI_TEST_EVENT: "测试 #test",
      },
      stdio: "ignore",
    });
    t.after(async () => {
      if (app.exitCode === null && !app.killed) app.kill();
      await rm(folder, { recursive: true, force: true });
    });
    const { page } = await setup(t, state, join(products, "YtivHost"));
    await page.goto(address);
    await page.waitForURL(blocked, { timeout: 20000 });
    await page.getByText("退出测试").waitFor();
    const deadline = Date.parse(
      await page.locator("time").getAttribute("datetime"),
    );
    const exited = once(app, "exit");
    app.kill("SIGTERM");
    await exited;
    const back = page.getByRole("button", { name: "返回原网站" });
    await back.waitFor({ timeout: 195000 });
    assert.ok(Date.now() >= deadline);
    assert.equal(page.url(), blocked);
    await back.click();
    await page.waitForURL(address);
  });
}

test("popup describes incognito and profile limits without restricting a second profile", async (t) => {
  const { page } = await setup(t);
  await page.goto(address);
  await page.waitForURL(blocked);
  assert.equal(
    await page.locator("header img").evaluate((el) => el.naturalWidth),
    128,
  );
  await page.goto(extension + "popup.html");
  assert.equal(
    await page.locator("h2 img").evaluate((el) => el.naturalWidth),
    128,
  );
  await page.getByText(/已连接到 Ytiv/).waitFor();
  await page.getByText(edge ? /InPrivate窗口未授权/ : /无痕窗口未授权/).waitFor();
  await page.getByText(/每个浏览器配置文件/).waitFor();
  const other = await chromium.launchPersistentContext("", {
    executablePath: process.env.CHROME_FOR_TESTING || chromium.executablePath(),
    headless: true,
    args: ["--host-resolver-rules=MAP * ~NOTFOUND"],
  });
  t.after(() => other.close());
  await other.route(/^https?:/, (route) =>
    route.fulfill({ body: "other profile", contentType: "text/html" }),
  );
  const otherPage = other.pages()[0];
  await otherPage.goto(address);
  assert.equal(await otherPage.locator("body").innerText(), "other profile");
});

test("an unused return button disappears when the website grant expires offline", async (t) => {
  const { page, publish, profile } = await setup(t);
  await page.goto(address);
  await page.waitForURL(blocked);
  await publish({
    ...state,
    revision: 2,
    grants: { "www.youtube.com": Date.now() + 2600 },
  });
  const back = page.getByRole("button", { name: "返回原网站" });
  await back.waitFor();
  await rm(join(profile, "reply"));
  await back.waitFor({ state: "hidden", timeout: 4000 });
  assert.equal(page.url(), blocked);
});

test("authorized incognito windows can display the local restriction page", async (t) => {
  const { page, context } = await setup(t);
  if (edge) {
    await page.goto("edge://extensions/?id=" + new URL(extension).hostname);
    await page.locator("standard-row").filter({ hasText: /InPrivate/ }).locator("fluent-switch").click();
  } else {
    await page.goto("chrome://extensions/");
    const developer = page.locator("extensions-toolbar #devMode");
    if (
      (await developer.getAttribute("aria-pressed")) !== "true" &&
      !(await developer.evaluate((el) => el.checked))
    )
      await developer.click();
    await page.goto("chrome://extensions/?id=" + new URL(extension).hostname);
    const toggle = page.locator("#allow-incognito cr-toggle");
    await toggle.click();
    await page.locator("#allow-incognito cr-toggle[checked]").waitFor();
  }
  await delay(1100);
  const popup = await context.newPage();
  await popup.goto(extension + "popup.html");
  await popup.getByText(edge ? /此配置的InPrivate窗口已授权/ : /此配置的无痕窗口已授权/).waitFor();
  const cdp = await context.newCDPSession(popup);
  await popup.evaluate(
    async (url) => chrome.windows.create({ url, incognito: true }),
    address,
  );
  for (let i = 0; i < 40; i++) {
    const { targetInfos } = await cdp.send("Target.getTargets");
    if (
      targetInfos.some(
        (item) =>
          item.url === blocked &&
          item.title === "此网站暂时受限 · Your Time is Valuable",
      )
    )
      return;
    await delay(100);
  }
  assert.fail("no local restriction page in the authorized incognito window");
});

if (process.env.YTIV_TEST_PAIR === "1") {
  test("calendar pair restricts existing tabs twice with a usable break", async (t) => {
    const host = resolve(
      "../../apps/macos/build/Build/Products/Debug/YtivHost",
    );
    const { page, context } = await setup(t, state, host);
    const chat = await context.newPage();
    await chat.goto("https://chatgpt.com/");
    await page.bringToFront();
    await page.goto(address);
    assert.equal(page.url(), address);
    for (let segment = 0; segment < 2; segment++) {
      await page.waitForURL(blocked, { timeout: 20000 });
      await page.getByText("日语面试", { exact: true }).waitFor();
      assert.equal(chat.url(), "https://chatgpt.com/");
      const back = page.getByRole("button", { name: "返回原网站" });
      assert.equal(await back.isVisible(), false);
      await back.waitFor({ timeout: 18000 });
      assert.equal(page.url(), blocked);
      await back.click();
      await page.waitForURL(address);
    }
  });
}

if (process.env.YTIV_TEST_DUAL === "1") {
  test("manual focus syncs with Edge and Chrome independently", async (t) => {
    const host = resolve("../../apps/macos/build/Build/Products/Debug/YtivHost");
    const chrome = await setup(t, state, host, false);
    const other = await setup(t, state, host, true);
    for (const { page } of [chrome, other]) {
      await page.goto(address);
      await page.waitForURL(blocked, { timeout: 10000 });
      await page.getByText("面试练习", { exact: true }).waitFor();
    }
    await delay(3000);
    await other.context.close();
    // Keep Chrome connected past Edge's ten-second grace period.
    await delay(15000);
  });
}

if (process.env.YTIV_TEST_CONNECTION === "1") {
  test("settings show Chrome while the real native host is connected", async (t) => {
    const host = resolve(
      "../../apps/macos/build/Build/Products/Debug/YtivHost",
    );
    const { page } = await setup(t, state, host);
    await page.goto(extension + "popup.html");
    await page.waitForFunction(
      async () => (await chrome.runtime.sendMessage("connection")) === true,
      undefined,
      { timeout: 10000 },
    );
    // Keep the browser alive for the Mac UI to observe the connection before teardown.
    await delay(4500);
  });
}
