import { __melange_wasm_composition as composition } from "./run.mjs";
import { runCurriedSemanticChecks } from "./function_semantic_checks.mjs";

const report = await runCurriedSemanticChecks(composition);
console.log(JSON.stringify(report));
