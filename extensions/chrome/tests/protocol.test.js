import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { readSnapshot } from "../dist/protocol.js";

const samples = JSON.parse(
  await readFile("../../fixtures/chrome-protocol.json"),
);

test("a connection accepts full state then rejects malformed, stale and foreign snapshots", () => {
  const { state, clear, invalidReplies } = samples;
  assert.deepEqual(readSnapshot(state), state);
  for (const reply of [
    ...invalidReplies,
    { ...state, revision: 3, domains: ["example.com/path"] },
    { ...state, revision: 3, grants: { "video.test": "forever" } },
    { ...state, revision: 3, endMs: -1 },
    { ...state, revision: 3, mode: "unknown" },
    { ...state, revision: 3, instance: "retired" },
    { ...state, revision: 1, name: "changed" },
  ]) {
    assert.equal(readSnapshot(reply, state), null);
  }
  assert.deepEqual(readSnapshot(clear, state), clear);
  assert.equal(readSnapshot(state, clear), null);
  const restarted = { ...state, instance: "restarted" };
  assert.deepEqual(readSnapshot(restarted), restarted);
});
