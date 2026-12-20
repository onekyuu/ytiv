import { appendFileSync } from "node:fs";

export function versionFor(tag) {
  const match =
    /^v((?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*))(?:-beta\.([1-9]\d*))?$/.exec(
      tag,
    );
  if (
    !match ||
    match[1].split(".").some((part) => Number(part) > 65534) ||
    Number(match[2]) >= 9999
  ) {
    throw new Error("Expected vX.Y.Z or vX.Y.Z-beta.N (N = 1..9998)");
  }
  const base = match[1];
  const build = Number(match[2] ?? 9999);
  return {
    release: tag.slice(1),
    base,
    build,
    numeric: base + "." + build,
    prerelease: !!match[2],
  };
}

if (import.meta.main) {
  const version = versionFor(process.env.YTIV_TAG);
  for (const [key, value] of Object.entries(version)) {
    appendFileSync(
      process.env.GITHUB_ENV,
      `YTIV_${key.toUpperCase()}=${value}\n`,
    );
  }
}
