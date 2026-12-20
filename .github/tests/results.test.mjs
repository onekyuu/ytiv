import assert from "node:assert/strict";
import test from "node:test";
import { checkReport } from "../scripts/results.mjs";

test("reject missing, empty, failed and wholly skipped required test suites", () => {
  for (const data of [
    "",
    "# tests 0\n# pass 0\n# fail 0\n# skipped 0",
    "# tests 2\n# pass 1\n# fail 1\n# skipped 0",
    "# tests 2\n# pass 0\n# fail 0\n# skipped 2",
  ]) {
    assert.throws(() => checkReport("node", data));
  }
  assert.throws(() => checkReport("swift", "Executed 5 tests, with 1 failure"));
  assert.throws(() =>
    checkReport("mac", '{"totalTestCount":0,"failedTests":0}'),
  );
  assert.throws(() =>
    checkReport(
      "dotnet",
      '<Counters total="3" passed="0" failed="0" notExecuted="3"/>',
    ),
  );
});

test("report actual passes and explicitly skipped tests", () => {
  assert.deepEqual(
    checkReport(
      "mac",
      '{"totalTestCount":130,"passedTests":128,"skippedTests":2,"failedTests":0}',
    ),
    { passed: 128, skipped: 2 },
  );
  assert.deepEqual(
    checkReport(
      "interactive",
      '<Counters total="27" passed="0" failed="0" notExecuted="27"/>',
    ),
    { passed: 0, skipped: 27 },
  );
  assert.equal(
    checkReport("swift", "Executed 34 tests, with 0 failures").passed,
    34,
  );
});

test("TRX counts explicit skipped cases even when the summary notExecuted counter is zero", () => {
  const trx =
    '<UnitTestResult outcome="NotExecuted"/><Counters total="7" passed="6" failed="0" notExecuted="0"/>';
  assert.deepEqual(checkReport("dotnet", trx), { passed: 6, skipped: 1 });
});
