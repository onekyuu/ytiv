import { appendFileSync, readFileSync } from "node:fs";

export function checkReport(kind, text) {
  let total, passed, skipped, failed;
  if (kind === "mac") {
    const report = JSON.parse(text);
    total = report.totalTestCount;
    passed = report.passedTests;
    failed = report.failedTests;
    skipped = report.skippedTests;
  } else if (kind === "node") {
    const count = (key) =>
      Number(text.match(new RegExp("^# " + key + " (\\d+)$", "m"))?.[1]);
    total = count("tests");
    passed = count("pass");
    failed = count("fail");
    skipped = count("skipped");
  } else if (kind === "swift") {
    const matches = text.matchAll(
      /Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?/g,
    );
    const last = [...matches].at(-1);
    total = Number(last?.[1]);
    skipped = Number(last?.[2] ?? 0);
    failed = Number(last?.[3]);
    passed = total - skipped - failed;
  } else if (kind === "dotnet" || kind === "interactive") {
    const counters = text.match(/<Counters\b[^>]+>/)?.[0] ?? "";
    const count = (key) =>
      Number(counters.match(new RegExp("\\b" + key + '="(\\d+)"'))?.[1]);
    total = count("total");
    passed = count("passed");
    failed = count("failed");
    // The xUnit adapter can emit skipped results while leaving notExecuted at zero.
    const explicit =
      text.match(/<UnitTestResult\b[^>]*\boutcome="NotExecuted"/g)?.length ?? 0;
    skipped = explicit || count("notExecuted");
  }
  if (
    ![total, passed, skipped, failed].every(Number.isSafeInteger) ||
    failed !== 0 ||
    total < 1 ||
    passed + skipped !== total ||
    (kind !== "interactive" && passed < 1) ||
    skipped < 0
  ) {
    throw new Error(
      `Invalid or failing ${kind} report: total=${total}, passed=${passed}, skipped=${skipped}, failed=${failed}`,
    );
  }
  return { passed, skipped };
}

if (import.meta.main) {
  const [, , kind, file, label] = process.argv;
  const { passed, skipped } = checkReport(kind, readFileSync(file, "utf8"));
  const line = `- ${label ?? kind} 通过 ${passed} 项，跳过 ${skipped} 项\n`;
  process.stdout.write(line);
  if (process.env.GITHUB_STEP_SUMMARY)
    appendFileSync(process.env.GITHUB_STEP_SUMMARY, line);
}
