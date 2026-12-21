import { createHash } from "node:crypto";
import {
  appendFileSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { versionFor } from "./version.mjs";

function file(path) {
  const stat = lstatSync(path);
  if (!stat.isFile() || !stat.size)
    throw new Error("Missing regular file: " + path);
  return readFileSync(path);
}

export function verifyGoogleClient(platform, release, id = "", secret = "", desktopExe) {
  const required = release && !versionFor("v" + release).prerelease;
  if (!id && !secret && !required) return;
  if (!/^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$/.test(id))
    throw new Error(platform + ": missing or invalid YTIV_GOOGLE_CLIENT_ID");
  if (!/^[A-Za-z0-9_-]+$/.test(secret))
    throw new Error(platform + ": missing or invalid YTIV_GOOGLE_CLIENT_SECRET");
  if (!desktopExe) return;

  // The uncompressed .NET bundle stores AssemblyMetadata strings with a byte-count prefix.
  const exe = file(desktopExe);
  for (const [key, value, variable] of [
    ["YtivGoogleClientID", id, "YTIV_GOOGLE_CLIENT_ID"],
    ["YtivGoogleClientSecret", secret, "YTIV_GOOGLE_CLIENT_SECRET"],
  ]) {
    const size = value.length;
    const length = size < 128 ? [size] : [0x80 | (size >> 8), size & 255];
    const metadata = Buffer.concat([Buffer.from(key), Buffer.from(length), Buffer.from(value)]);
    if (!exe.includes(metadata))
      throw new Error("windows: " + variable + " does not match Ytiv.Desktop");
  }
}

export function verifyChrome(directory, numeric) {
  const manifest = JSON.parse(file(join(directory, "manifest.json")));
  const id = createHash("sha256")
    .update(Buffer.from(manifest.key, "base64"))
    .digest("hex")
    .slice(0, 32)
    .replace(/./g, (n) => String.fromCharCode(97 + parseInt(n, 16)));
  if (
    id !== "kkjebfhpdhgdkgkfkbekpjmmgdfheonn" ||
    manifest.version !== numeric
  ) {
    throw new Error("Unexpected embedded Chrome identity or version");
  }
  for (const name of [
    "worker.js",
    "platform.js",
    "blocked.html",
    "popup.html",
    "icon-32.png",
    "icon-64.png",
    "icon-128.png",
  ])
    file(join(directory, name));
}

function names(platform, version) {
  const base = "Ytiv-" + version.release;
  if (platform === "mac")
    return [`Ytiv-${version.base}.dmg`, base + "-macOS.dmg"];
  if (platform === "windows")
    return [base + "-win-x64.exe", base + "-win-x64.exe"];
  throw new Error("Unknown platform");
}

function verifiedFile(dir, name) {
  const data = file(join(dir, name));
  const hash = createHash("sha256").update(data).digest("hex");
  const checksum = file(join(dir, name + ".sha256"))
    .toString()
    .trim();
  // PowerShell writes uppercase hex, shasum lowercase. Keep the filename case-sensitive.
  if (
    checksum.slice(0, 64).toLowerCase() !== hash ||
    checksum.slice(64) !== "  " + name
  ) {
    throw new Error("Incorrect SHA256 for " + name);
  }
  return { data, hash };
}

export function stageNative(platform, dir, out, { sha, run, version }) {
  const [original, name] = names(platform, version);
  const { data, hash } = verifiedFile(dir, original);
  if (
    platform === "windows" &&
    (data.length < 64 ||
      data.toString("ascii", 0, 2) !== "MZ" ||
      data.readUInt32LE(data.readUInt32LE(60)) !== 0x4550)
  ) {
    throw new Error("Invalid Windows installer");
  }
  if (
    platform === "mac" &&
    data.toString("ascii", data.length - 512, data.length - 508) !== "koly"
  ) {
    throw new Error("Invalid DMG trailer");
  }
  mkdirSync(out, { recursive: true });
  writeFileSync(join(out, name), data);
  writeFileSync(join(out, name + ".sha256"), hash + "  " + name + "\n");
  const record = {
    platform,
    sha,
    run,
    release: version.release,
    name,
    hash,
    bytes: data.length,
  };
  writeFileSync(join(out, "origin.json"), JSON.stringify(record) + "\n");
  console.log(JSON.stringify(record));
}

export function collect(root, { sha, run, version }) {
  const assets = [];
  for (const platform of ["mac", "windows"]) {
    const dir = join(root, "native-" + platform);
    const record = JSON.parse(file(join(dir, "origin.json")));
    const [, name] = names(platform, version);
    const { data, hash } = verifiedFile(dir, name);
    if (
      !sha ||
      !run ||
      record.sha !== sha ||
      record.run !== run ||
      record.platform !== platform ||
      record.release !== version.release ||
      record.name !== name ||
      record.hash !== hash ||
      record.bytes !== data.length
    ) {
      throw new Error("Unexpected build origin or content: " + name);
    }
    assets.push(
      { name, data },
      { name: name + ".sha256", data: file(join(dir, name + ".sha256")) },
    );
  }
  return assets;
}

if (import.meta.main) {
  const [, , command, directory] = process.argv;
  if (command === "google") {
    verifyGoogleClient(
      directory,
      process.env.YTIV_RELEASE,
      process.env.YTIV_GOOGLE_CLIENT_ID,
      process.env.YTIV_GOOGLE_CLIENT_SECRET,
      process.argv[4],
    );
  } else if (command === "extension") {
    verifyChrome(directory, process.env.YTIV_NUMERIC);
  } else {
    const origin = {
      version: versionFor(process.env.YTIV_TAG),
      sha: process.env.GITHUB_SHA,
      run: process.env.GITHUB_RUN_ID,
    };
    if (command === "combine") {
      const assets = collect(directory, origin);
      const output = mkdtempSync(
        join(process.env.RUNNER_TEMP, "ytiv-installers-"),
      );
      for (const { name, data } of assets)
        writeFileSync(join(output, name), data);
      appendFileSync(process.env.GITHUB_OUTPUT, `path=${output}\n`);
    } else {
      stageNative(command, directory, "native", origin);
    }
  }
}
