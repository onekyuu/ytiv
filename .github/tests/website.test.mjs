import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const languages = { "zh-CN": "/ytiv/", en: "/ytiv/en/", ja: "/ytiv/ja/" };

function readPage(path) {
  return readFileSync(
    new URL(`../../website${path}index.html`, import.meta.url),
    "utf8",
  );
}

test("Ytiv home pages explain calendar access and offer both desktop releases", () => {
  for (const [language, path] of Object.entries(languages)) {
    const html = readPage(path);
    assert.ok(html.includes(`<html lang="${language}">`), path);
    for (const text of [
      "Ytiv",
      "Google",
      "CalDAV",
      "Apple",
      "Chrome",
      "Edge",
      "-macOS.dmg",
      "-win-x64.exe",
    ]) {
      assert.ok(html.includes(text), `${path} missing ${text}`);
    }
    assert.ok(
      html.includes('href="https://github.com/onekyuu/ytiv/releases/latest"'),
      path,
    );
  }
});

test("Home pages illustrate an hour of writing", () => {
  for (const path of Object.values(languages)) {
    const home = readPage(path);
    assert.ok(home.includes("#write"), path);
    assert.ok(home.includes("09:00") && home.includes("10:00"), path);
    assert.doesNotMatch(home, /面试|面接|interview|#jp|focus(-dark)?\.png/i);
  }
});

test("Each home links to local privacy disclosures and terms", () => {
  for (const path of Object.values(languages)) {
    const home = readPage(path);
    for (const section of ["privacy/", "terms/"]) {
      const url = path + section;
      assert.ok(home.includes(`href="${url}"`), url);
      const page = readPage(url);
      assert.ok(page.includes("Edge"), url);
      assert.match(page, /个人开发者|independent developer|個人の開発者/);
      assert.ok(page.includes('href="mailto:works@keyu.email"'), url);
      assert.match(page, />\s*works@keyu\.email\s*<\/a/);
    }
    const privacy = readPage(path + "privacy/").replace(/\s+/g, " ");
    for (const text of [
      "calendar.calendarlist.readonly",
      "calendar.events.readonly",
      "CalDAV",
      "Limited Use",
      "https://myaccount.google.com/connections",
    ]) {
      assert.ok(privacy.includes(text), `${path}privacy/ missing ${text}`);
    }
    assert.match(readPage(path + "terms/"), /未提交|unsaved|未送信/);
  }
});

test("Footers link to both policies without a developer contact", () => {
  for (const path of Object.values(languages)) {
    for (const section of ["", "privacy/", "terms/"]) {
      const url = path + section;
      const footer = readPage(url).match(/<footer\b[\s\S]*?<\/footer>/)?.[0];
      assert.ok(footer?.includes(`href="${path}privacy/"`), url);
      assert.ok(footer.includes(`href="${path}terms/"`), url);
      assert.doesNotMatch(footer, /联系开发者|contact|お問い合わせ|@/i, url);
    }
  }
});

test("Language links preserve the page and all resources stay under /ytiv/", () => {
  for (const [language, path] of Object.entries(languages)) {
    for (const section of ["", "privacy/", "terms/"]) {
      const url = path + section;
      const page = readPage(url);
      assert.ok(page.includes(`<html lang="${language}">`), url);
      assert.ok(page.includes(`href="https://keyu.wang${url}"`), url);
      assert.doesNotMatch(page, /<script\b/i);
      const links = [...page.matchAll(/<a\s[^>]*?href="([^"]+)"/g)].map(
        (match) => match[1],
      );
      assert.ok(links.includes(path), url);
      for (const base of Object.values(languages)) {
        assert.ok(links.includes(base + section), `${url} → ${base + section}`);
      }
      for (const [, asset] of page.matchAll(
        /<(?:img|source|use|link)\s[^>]*?(?:href|src|srcset)="([^"]+)"/g,
      )) {
        if (asset === "https://keyu.wang" + url) continue;
        const file = new URL(asset, "https://keyu.wang" + url);
        assert.equal(file.origin, "https://keyu.wang");
        assert.match(file.pathname, /^\/ytiv\/assets\//);
        assert.ok(
          readFileSync(
            new URL(`../../website${file.pathname}`, import.meta.url),
          ).length > 0,
        );
      }
    }
  }
});
