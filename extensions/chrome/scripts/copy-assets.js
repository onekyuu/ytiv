import { copyFile, readFile, writeFile } from "node:fs/promises";

if (process.env.YTIV_NUMERIC) {
  const manifest = JSON.parse(await readFile("manifest.json", "utf8"));
  manifest.version = process.env.YTIV_NUMERIC;
  await writeFile(
    "dist/manifest.json",
    JSON.stringify(manifest, null, 2) + "\n",
  );
} else {
  await copyFile("manifest.json", "dist/manifest.json");
}

for (const file of ["popup.html", "blocked.html", "blocked.css"]) {
  await copyFile(file, `dist/${file}`);
}

// ICNS stores the Retina and 128px renditions as complete PNG files.
const icon = await readFile("../../apps/macos/Ytiv/Ytiv.icns");
const sizes = new Map([
  ["ic11", 32],
  ["ic12", 64],
  ["ic07", 128],
]);
for (let offset = 8; offset < icon.length;) {
  const type = icon.toString("ascii", offset, offset + 4);
  const length = icon.readUInt32BE(offset + 4);
  if (length < 8 || offset + length > icon.length) throw Error("Invalid ICNS");
  const size = sizes.get(type);
  if (size) {
    const png = icon.subarray(offset + 8, offset + length);
    if (png.readUInt32BE(0) !== 0x89504e47) throw Error("Expected PNG");
    await writeFile(`dist/icon-${size}.png`, png);
    sizes.delete(type);
  }
  offset += length;
}
if (sizes.size) throw Error("Missing Ytiv app icon sizes");
