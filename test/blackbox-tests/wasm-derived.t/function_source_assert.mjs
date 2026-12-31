import { __melange_wasm_composition as composition } from "./run.mjs";
import { runCurriedSemanticChecks } from "./function_semantic_checks.mjs";
import { runStageJoinSemanticChecks } from "./stage_join_semantic_checks.mjs";

let report;
if (process.argv[2] === undefined) {
  report = await runCurriedSemanticChecks(composition);
} else if (process.argv[2] === "stage") {
  report = {stageJoin: await runStageJoinSemanticChecks(composition)};
} else {
  throw new Error("use no argument for structured or `stage` for stage joins");
}
console.log(JSON.stringify(report));
