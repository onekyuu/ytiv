import { createHash } from "node:crypto";
import { versionFor } from "./version.mjs";
import { collect } from "./artifacts.mjs";

export async function prepareDraft(
  { event, ref, protectedTag, sha, files },
  api,
) {
  if (
    event !== "push" ||
    !protectedTag ||
    !ref.startsWith("refs/tags/") ||
    !/^[0-9a-f]{40}$/.test(sha)
  ) {
    throw new Error("Expected a protected tag push");
  }
  const tag = ref.slice("refs/tags/".length);
  const version = versionFor(tag);
  if (
    files.length !== 4 ||
    new Set(files.map((file) => file.name)).size !== 4
  ) {
    throw new Error("Incomplete release");
  }
  const source = `<!-- ytiv-source:${sha} -->`;
  const matching = (await api.list()).filter((item) => item.tag_name === tag);
  if (matching.length > 1 || (await api.current(tag)) !== sha) {
    throw new Error("Tag moved or multiple releases found");
  }
  const draft =
    matching[0] ??
    (await api.create({
      tag_name: tag,
      name: "Ytiv " + tag,
      target_commitish: sha,
      draft: true,
      prerelease: version.prerelease,
      body: [
        source,
        "## 安装说明",
        "- macOS 14 及以上通用版（Apple 芯片和 Intel），使用固定自签名证书，未公证。首次从临时签名版升级时，系统可能再次请求授权。",
        "- Windows 11 x64 精简版未签名，依赖 .NET 10 Desktop Runtime x64。缺失时可同意安装器从微软下载并验证，或手动安装后复检。",
        "- 请在安装前核对相应的 SHA256 文件。升级后在 Chrome 扩展管理页重新加载 Ytiv。",
        "",
        "公开前请确认通知与声音、运行时提权与回退、Chrome 宿主及真实账号的实机验收范围。",
      ].join("\n"),
    }));
  if (
    !draft.draft ||
    !draft.body?.includes(source) ||
    draft.prerelease !== version.prerelease
  ) {
    throw new Error("Published or unrelated release, refusing to modify it");
  }

  // Check all existing uploads before writing even the first missing file.
  const pending = new Map(files.map((file) => [file.name, file]));
  for (const asset of draft.assets) {
    const file = pending.get(asset.name);
    if (
      !file ||
      asset.state !== "uploaded" ||
      asset.digest !== digest(file.data)
    ) {
      throw new Error("Conflicting release asset: " + asset.name);
    }
    pending.delete(asset.name);
  }
  for (const file of pending.values()) {
    if ((await api.current(tag)) !== sha)
      throw new Error("Tag moved during upload");
    const uploaded = await api.upload(draft.id, file);
    if (
      uploaded.name !== file.name ||
      uploaded.digest !== digest(file.data) ||
      uploaded.state !== "uploaded"
    ) {
      throw new Error("Upload verification failed: " + file.name);
    }
  }
}

function digest(data) {
  return "sha256:" + createHash("sha256").update(data).digest("hex");
}

function github(repo, token) {
  if (!repo || !token) throw new Error("Missing release credentials");
  const base = "https://api.github.com/repos/" + repo;
  async function request(url, body, type = "application/json") {
    const response = await fetch(url, {
      method: body ? "POST" : "GET",
      headers: {
        Authorization: "Bearer " + token,
        Accept: "application/vnd.github+json",
        "Content-Type": type,
        "X-GitHub-Api-Version": "2022-11-28",
      },
      redirect: "error",
      body,
      signal: AbortSignal.timeout(120000),
    });
    if (!response.ok)
      throw new Error("GitHub release request failed: HTTP " + response.status);
    return response.json();
  }
  return {
    async current(tag) {
      const commit = await request(
        base + "/commits/" + encodeURIComponent("refs/tags/" + tag),
      );
      return commit.sha;
    },
    async list() {
      // The endpoint for a single published tag does not enumerate unpublished drafts.
      const releases = [];
      for (let page = 1; ; page++) {
        const batch = await request(
          base + "/releases?per_page=100&page=" + page,
        );
        releases.push(...batch);
        if (batch.length < 100) return releases;
      }
    },
    create: (body) => request(base + "/releases", JSON.stringify(body)),
    async upload(id, { name, data }) {
      const release = await request(base + "/releases/" + id);
      if (!release.draft)
        throw new Error("Release was published during upload");
      const url = new URL(
        `https://uploads.github.com/repos/${repo}/releases/${id}/assets`,
      );
      url.searchParams.set("name", name);
      return request(url, data, "application/octet-stream");
    },
  };
}

if (import.meta.main) {
  const {
    GITHUB_EVENT_NAME: event,
    GITHUB_REF: ref,
    GITHUB_SHA: sha,
    GITHUB_RUN_ID: run,
  } = process.env;
  const version = versionFor(process.env.GITHUB_REF_NAME);
  const files = collect("incoming", { sha, run, version });
  await prepareDraft(
    {
      event,
      ref,
      sha,
      files,
      protectedTag: process.env.GITHUB_REF_PROTECTED?.toLowerCase() === "true",
    },
    github(process.env.GITHUB_REPOSITORY, process.env.GH_TOKEN),
  );
}
