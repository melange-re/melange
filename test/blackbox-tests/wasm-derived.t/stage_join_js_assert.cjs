"use strict";
const assert = require("node:assert/strict");
const { join } = require("node:path");
const provider = require(join(process.argv[2], "Z_stage_join_provider.js"));
const consumer = require(join(process.argv[2], "A_stage_join_consumer.js"));
const observed = [
  consumer.initial_false, consumer.initial_true,
  consumer.residual_false, consumer.residual_true,
  consumer.initial_choice, consumer.residual_choice, consumer.nonmonotonic,
];
assert.deepEqual(observed, [16, 6, 26, 16, 16, 26, 6]);
console.log(JSON.stringify({observed, stage_join_javascript_reference: true}));
