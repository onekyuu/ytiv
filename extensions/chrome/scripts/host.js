import { constants } from "node:fs";
import { access, mkdir, readFile, unlink, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join, resolve } from "node:path";

const [, , action, executable, userDataDir, browser = "chrome"] = process.argv;
if (
  !["install", "remove"].includes(action) ||
  !executable ||
  !["chrome", "edge"].includes(browser)
) {
  throw new Error(
    "Usage: node scripts/host.js install|remove YtivHost [BrowserUserDataDir] [chrome|edge]",
  );
}

const root =
  userDataDir ??
  join(
    homedir(),
    "Library/Application Support",
    browser === "edge" ? "Microsoft Edge" : "Google/Chrome",
  );
const directory = join(root, "NativeMessagingHosts");
const manifest = {
  name: browser === "edge" ? "local.ytiv.mac.edge" : "local.ytiv.mac",
  description: "Ytiv local handshake",
  path: resolve(executable),
  type: "stdio",
  allowed_origins: ["chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"],
};
const file = join(directory, manifest.name + ".json");
const contents = JSON.stringify(manifest, null, 2) + "\n";
if (action === "install") {
  await access(manifest.path, constants.X_OK);
  await mkdir(directory, { recursive: true });
  await writeFile(file, contents, { flag: "wx", mode: 0o600 });
} else {
  if ((await readFile(file, "utf8")) !== contents) {
    throw new Error(
      "Registration differs from this installation. File preserved.",
    );
  }
  await unlink(file);
}
