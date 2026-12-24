import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { prepareDraft } from "../scripts/draft.mjs";

const sha = "b".repeat(40);
const tag = "v1.2.3-beta.4";
function run(ref = tag) {
  const packages = ["macOS.dmg", "win-x64.exe"].map(
    (suffix) => `Ytiv-${ref.slice(1)}-${suffix}`,
  );
  const files = packages
    .flatMap((name) => [name, name + ".sha256"])
    .map((name) => ({ name, data: Buffer.from(name) }));
  return {
    event: "push",
    ref: "refs/tags/" + ref,
    protectedTag: true,
    sha,
    files,
  };
}

function fake() {
  return {
    writes: [],
    releases: [],
    current: async () => sha,
    async list() {
      return this.releases;
    },
    async create(body) {
      this.writes.push("create");
      const release = { ...body, id: 77, assets: [] };
      this.releases.push(release);
      return release;
    },
    async upload(id, file) {
      assert.equal(id, 77);
      this.writes.push(file.name);
      const asset = {
        name: file.name,
        state: "uploaded",
        digest:
          "sha256:" + createHash("sha256").update(file.data).digest("hex"),
      };
      this.releases[0].assets.push(asset);
      return asset;
    },
  };
}

test("reject untrusted events and incomplete builds without writes", async () => {
  for (const change of [
    { event: "pull_request" },
    { ref: "refs/heads/main" },
    { ref: "refs/tags/v1" },
    { protectedTag: false },
    { files: run().files.slice(2) },
  ]) {
    const api = fake();
    await assert.rejects(prepareDraft({ ...run(), ...change }, api));
    assert.deepEqual(api.writes, []);
  }
});

test("create only a draft with four assets, correct channel and installation notes", async () => {
  for (const ref of [tag, "v1.2.3"]) {
    const api = fake();
    const context = run(ref);
    await prepareDraft(context, api);
    const draft = api.releases[0];
    assert.equal(draft.draft, true);
    assert.equal(draft.prerelease, ref === tag);
    assert.equal(draft.target_commitish, sha);
    assert.equal(draft.tag_name, ref);
    assert.match(draft.body, /Desktop Runtime/);
    assert.match(draft.body, /固定自签名证书/);
    assert.match(draft.body, /未公证/);
    assert.match(draft.body, /未签名/);
    assert.deepEqual(
      draft.assets.map((a) => a.name),
      context.files.map((f) => f.name),
    );
  }
});

test("resume a partial upload without replacing existing files or duplicating drafts", async () => {
  const api = fake();
  const upload = api.upload;
  api.upload = async function (id, file) {
    if (this.writes.length === 3) throw new Error("interrupted");
    return upload.call(this, id, file);
  };
  await assert.rejects(prepareDraft(run(), api), /interrupted/);
  api.upload = upload;
  await prepareDraft(run(), api);
  await prepareDraft(run(), api);
  assert.deepEqual(api.writes, ["create", ...run().files.map((f) => f.name)]);
});

test("refuse moved tags, published releases and conflicting assets before any write", async () => {
  for (const change of ["moved", "published", "commit", "conflict"]) {
    const api = fake();
    await prepareDraft(run(), api);
    const draft = api.releases[0];
    if (change === "moved") api.current = async () => "c".repeat(40);
    if (change === "published") draft.draft = false;
    if (change === "commit") draft.body = "different build";
    if (change === "conflict") {
      draft.assets.shift();
      draft.assets[1].digest = "sha256:wrong";
    }
    api.writes = [];
    await assert.rejects(prepareDraft(run(), api));
    assert.deepEqual(api.writes, []);
  }
});
