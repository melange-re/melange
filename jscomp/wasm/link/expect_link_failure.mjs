import { spawnSync } from "node:child_process";

const [runner, ...expected] = process.argv.slice(2);
if (!runner || expected.length === 0) throw new Error("usage: expect_link_failure.mjs RUNNER EXPECTED ...");
const result = spawnSync(process.execPath, [runner], { encoding: "utf8" });
const output = (result.stdout || "") + (result.stderr || "");
if (result.status === 0) throw new Error("negative control unexpectedly linked/ran: " + output);
if (!expected.some(fragment => output.includes(fragment))) {
  throw new Error(`rejection lacked expected ${JSON.stringify(expected)}: status=${result.status} signal=${result.signal || "none"}\n${output}`);
}
console.log(JSON.stringify({ status: "targeted-rejection", exact_status: result.status, expected }));
