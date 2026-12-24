import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";
import { parse } from "yaml";

function workflow(name) {
  const path = new URL(`../workflows/${name}.yml`, import.meta.url);
  return existsSync(path) ? parse(readFileSync(path, "utf8")) : {};
}

test("branch pushes and PRs run read-only checks, tags use the release path", () => {
  const ci = workflow("ci");
  assert.deepEqual(ci.on?.push, { branches: ["**"] });
  assert.ok("pull_request" in ci.on && "workflow_call" in ci.on);
  assert.ok(!("pull_request_target" in ci.on));
  assert.deepEqual(ci.permissions, { contents: "read" });
  for (const job of Object.values(ci.jobs)) {
    assert.equal(job.permissions, undefined);
    assert.doesNotMatch(JSON.stringify(job), /secrets\.|contents: write/);
  }
});

test("default builds require CI and both native packages without write access", () => {
  const build = workflow("build");
  assert.deepEqual(Object.keys(build.on ?? {}).sort(), [
    "workflow_call",
    "workflow_dispatch",
  ]);
  assert.deepEqual(build.permissions, { contents: "read" });
  assert.equal(build.jobs.ci.uses, "./.github/workflows/ci.yml");
  for (const job of ["mac", "windows"])
    assert.equal(build.jobs[job].needs, "ci");
  assert.deepEqual(build.jobs.combine.needs, ["mac", "windows"]);
  assert.doesNotMatch(JSON.stringify(build), /contents: write|StageOnly/);
  assert.doesNotMatch(JSON.stringify([build.env, build.jobs.ci, build.jobs.combine]), /secrets\./);
});

test("manual Windows packaging keeps shared and Windows checks without a Mac signer", () => {
  const build = workflow("build");
  const ci = workflow("ci");
  const option = build.on.workflow_dispatch.inputs.windows_only;
  assert.equal(option?.type, "boolean");
  assert.equal(option.default, false);
  assert.equal(build.on.workflow_call.inputs.windows_only, undefined);
  assert.equal(
    build.jobs.ci.with.windows_only,
    "${{ inputs.windows_only || false }}",
  );
  assert.equal(ci.on.workflow_call.inputs.windows_only.default, false);
  for (const job of [ci.jobs.mac, build.jobs.mac])
    assert.equal(job.if, "${{ !inputs.windows_only }}");
  for (const job of [ci.jobs.checks, ci.jobs.windows, build.jobs.windows])
    assert.equal(job.if, undefined);
});

test("only the protected tag draft job receives write permission", () => {
  const release = workflow("release");
  assert.deepEqual(release.on?.push?.tags, ["v*"]);
  assert.equal(release.permissions.contents, "read");
  assert.equal(release.jobs.build.uses, "./.github/workflows/build.yml");
  assert.equal(release.jobs.draft.needs, "build");
  assert.equal(release.jobs.draft.permissions.contents, "write");
  assert.match(release.jobs.draft.if, /github.ref_protected/);
  assert.equal(release.concurrency["cancel-in-progress"], false);
});

test("both build triggers bind only the platform Google client to the native package step", () => {
  const { jobs, on } = workflow("build");
  const release = workflow("release");
  const credentials = {};
  for (const [job, packageScript, variable] of [
    ["mac", "apps/macos/scripts/package.sh", "YTIV_GOOGLE_MACOS_CLIENT_ID"],
    ["windows", "apps/windows/installer/build.ps1", "YTIV_GOOGLE_WINDOWS_CLIENT_ID"],
  ]) {
    const step = jobs[job].steps.find((s) => s.run?.includes(packageScript));
    assert.equal(step.env?.YTIV_GOOGLE_CLIENT_ID, "${{ vars." + variable + " }}");
    const key = variable.replace(/_ID$/, "_SECRET");
    credentials[key] = "${{ secrets." + key + " }}";
    assert.equal(step.env.YTIV_GOOGLE_CLIENT_SECRET, credentials[key]);
    assert.deepEqual(on.workflow_call.secrets[key], { required: true });
    assert.deepEqual(JSON.stringify(jobs[job]).match(/secrets\.\w+/g), ["secrets." + key]);
    assert.doesNotMatch(step.run, /\$\{\{|CLIENT_SECRET/);
  }
  assert.deepEqual(release.jobs.build.secrets, credentials);
  assert.doesNotMatch(JSON.stringify(release.jobs.draft), /GOOGLE|CLIENT_SECRET/);
  assert.doesNotMatch(JSON.stringify(workflow("ci")), /vars\.YTIV_GOOGLE|CLIENT_SECRET/);
});

test("upload consumes the directory returned by the combine step", () => {
  const { steps } = workflow("build").jobs.combine;
  const combine = steps.find((step) =>
    step.run?.includes("artifacts.mjs combine"),
  );
  assert.ok(combine.id);
  assert.equal(
    steps.at(-1).with.path,
    "${{ steps." + combine.id + ".outputs.path }}",
  );
});
