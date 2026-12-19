// Run by Chrome in a temporary profile. Each request sees the latest test snapshot.
const fs = require("node:fs");
const path = require("node:path");
const file = (name) => path.join(__dirname, name);
let input = Buffer.alloc(0);
process.stdin.on("data", (chunk) => {
  input = Buffer.concat([input, chunk]);
  while (input.length >= 4 && input.length >= input.readUInt32LE() + 4) {
    const end = input.readUInt32LE() + 4;
    const request = JSON.parse(input.subarray(4, end));
    input = input.subarray(end);
    fs.appendFileSync(file("requests"), JSON.stringify(request) + "\n");
    if (!fs.existsSync(file("reply"))) process.exit(0);
    const payload =
      request.type === "unlock"
        ? Buffer.from(
            JSON.stringify({ v: 1, type: "unlockResult", accepted: true }),
          )
        : fs.readFileSync(file("reply"));
    const header = Buffer.alloc(4);
    header.writeUInt32LE(payload.length);
    process.stdout.write(Buffer.concat([header, payload]));
  }
});
