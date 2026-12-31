"use strict";
const assert = require("node:assert/strict");
const { join } = require("node:path");
const root = process.argv[2];
const provider = require(join(root, "Z_structured_provider.js"));
const consumer = require(join(root, "A_structured_consumer.js"));
const observed = [
  consumer.tuple_unary, consumer.tuple_direct, consumer.tuple_partial,
  consumer.imported_tuple_partial, consumer.record_direct, consumer.record_partial,
  consumer.list_direct, consumer.list_partial, consumer.nested_result,
  consumer.shared_first, consumer.shared_second, Number(consumer.shared_alias_identity),
  consumer.recursive_result, consumer.mutual_even, consumer.mutual_odd,
  Number(consumer.imported_tuple_alias_identity),
];
assert.deepEqual(observed, [8, 708, 708, 304, 708, 708, 708, 708, 6, 13, 20, 1, 5, 11, 111, 1]);
assert.equal(provider.shared_nested, provider.shared_nested_alias);
assert.equal(provider.tuple_binary_identity, true);
console.log(JSON.stringify({observed, shared_closure_identity: true, tuple_projection_identity: true}));
