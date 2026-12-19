import { copyFile } from "node:fs/promises";

for (const file of ["manifest.json", "popup.html", "blocked.html", "blocked.css"]) {
  await copyFile(file, `dist/${file}`);
}
