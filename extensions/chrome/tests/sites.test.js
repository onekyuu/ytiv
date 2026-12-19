import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { isRestricted } from "../dist/sites.js";

const rules = JSON.parse(await readFile("../../fixtures/domain-rules.json"));

test("only top-level web addresses matching the shared domain rules are restricted", () => {
  for (const { mode, domains, host, allowed } of rules) {
    const state = { type: "state", mode, domains, endMs: 2000, grants: {} };
    assert.equal(
      isRestricted(state, "https://" + host + ":443/watch?v=1", 1000),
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
      isRestricted(
        { type: "state", mode: "allow", domains: [], endMs: 2000, grants: {} },
        url,
        1000,
      ),
      false,
    );
  }
});
