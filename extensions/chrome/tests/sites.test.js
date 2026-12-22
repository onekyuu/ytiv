import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { allowedPage, isRestricted } from "../dist/sites.js";

test("shared page rules normalize pasted and visited addresses", async () => {
  const pages = JSON.parse(await readFile("../../fixtures/allowed-pages.json"));
  assert.ok(pages.length);
  for (const { url, expected } of pages) {
    assert.equal(allowedPage(url), expected, url);
  }
});

const rules = JSON.parse(await readFile("../../fixtures/domain-rules.json"));

test("allow pages restrict other videos and preserve domain and grant rules", async () => {
  const { pageState } = JSON.parse(
    await readFile("../../fixtures/chrome-protocol.json"),
  );
  const video = "https://www.bilibili.com/video/BV1AbC2De3Fg";
  for (const url of [
    video + "/?trackid=demo&p=3&t=20",
    "https://www.youtube.com/watch?list=demo&v=aBcdEFg_1-2&t=61",
    "https://youtu.be/aBcdEFg_1-2",
    "https://example.org/Docs/?id=12&utm_source=demo#part",
    "https://notes.work.test/any",
  ])
    assert.equal(await isRestricted(pageState, url, 1000), false, url);
  for (const url of [
    video + "2",
    video + "/comments",
    video.toLowerCase(),
    video.replace(".com/", ".com.evil.test/"),
    "https://www.bilibili.com/",
    "https://search.bilibili.com/",
    "https://www.youtube.com/watch?v=aBcdEFg_1-3",
    "https://www.youtube.com/watch?v=aBcdEFg_1-2&v=other",
    "https://example.org/Docs?id=13",
    "https://example.org/docs?id=12",
    "https://sub.example.org/Docs?id=12",
    "https://example.org:8080/Docs?id=12",
    "http://example.org/Docs?id=12",
  ])
    assert.equal(await isRestricted(pageState, url, 1000), true, url);
  const grant = { ...pageState, grants: { "www.bilibili.com": 1500 } };
  assert.equal(await isRestricted(grant, video + "2", 1000), false);
  assert.equal(await isRestricted(grant, video + "2", 1500), true);
  assert.equal(await isRestricted(grant, video + "2", grant.endMs), false);
  assert.equal(
    await isRestricted(
      { ...pageState, mode: "block", domains: ["bilibili.com"] },
      video,
      1000,
    ),
    true,
  );
});

test("only top-level web addresses matching the shared domain rules are restricted", async () => {
  for (const { mode, domains, host, allowed } of rules) {
    const state = { type: "state", mode, domains, endMs: 2000, grants: {} };
    assert.equal(
      await isRestricted(state, "https://" + host + ":443/watch?v=1", 1000),
      !allowed,
      host,
    );
  }
  for (const url of [
    "chrome://settings",
    "chrome-extension://abc/blocked.html",
    "file:///draft",
    "invalid",
  ]) {
    assert.equal(
      await isRestricted(
        { type: "state", mode: "allow", domains: [], endMs: 2000, grants: {} },
        url,
        1000,
      ),
      false,
    );
  }
});
