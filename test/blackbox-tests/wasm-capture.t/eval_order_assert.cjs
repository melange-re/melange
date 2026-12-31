"use strict";
const m = require(process.argv[2]);
const runtime = process.argv[3] || "node";
expect(runtime === "bun" ? Boolean(process.versions.bun) : !process.versions.bun,
  "runtime identity must match requested runner");
function expect(condition, message) {
  if (!condition) throw new Error(message);
}
function listValues(value) {
  const result = [];
  for (let tail = value; tail !== 0; tail = tail.tl) result.push(tail.hd);
  return result;
}
function same(actual, expected, name) {
  expect(JSON.stringify(actual) === JSON.stringify(expected),
    `${name}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
}
function events(expected, name) { same(listValues(m.events.contents).reverse(), expected, name); }
const report = [];
function counters(name) {
  report.push({name, events:listValues(m.events.contents).reverse(), target:m.target_count.contents,
    argument:m.argument_count.contents, body:m.body_count.contents});
  m.clear();
}
expect(m.alias_identity === true, "target alias identity");
m.clear();
expect(m.one() === 143, "direct one result");
events([21,10,90], "argument(s), target once, body once");
same([m.target_count.contents,m.argument_count.contents,m.body_count.contents], [1,1,1], "direct one exactly once");
counters("direct-one");
expect(m.two() === 243, "direct two result");
events([21,22,10,90], "two arguments left-to-right, target once, body once");
same([m.target_count.contents,m.argument_count.contents,m.body_count.contents], [1,2,1], "direct two exactly once");
counters("direct-two");
expect(m.nested() === 815, "nested result");
events([41,42,10,90,32,10,90], "nested application order");
same([m.target_count.contents,m.argument_count.contents,m.body_count.contents], [2,3,2], "nested exactly once");
counters("nested");
expect(m.unit_result === 17 && m.zero_concept_is_a_constant === 0, "unit versus constant");
same(listValues(m.initial_unit_events), [10], "unit application performs one recorded target effect");
same(m.initial_unit_counters, [1,0,0], "unit target counter snapshot");
counters("zero conceptual constant");
expect(m.run16() === 136, "sixteen result");
events([...Array.from({length:16},(_,i)=>i+1),10,90], "sixteen order");
same([m.target_count.contents,m.argument_count.contents,m.body_count.contents], [1,16,1], "sixteen exactly once");
counters("sixteen");
same(listValues(m.pending_events), [1,2,3,4,5,6,7,8,10], "partial prefix once");
same(m.pending_counters, [1,8,0], "partial prefix counters");
expect(m.completed === 136, "partial completion result");
same(m.completion_counters, [0,8,1], "partial completion counters");
same(listValues(m.completion_events), [9,10,11,12,13,14,15,16,90], "partial continuation order");
const prefixes = listValues(m.prefix_results);
expect(prefixes.length === 16 && prefixes.every(value => value === 136), "fifteen prefixes plus full");
report.push({phase:"prefixes", observed:15, values:prefixes});
same(listValues(m.over_const_results), [6,6], "genuine overapplied source");
const groupings = listValues(m.over_results);
same(groupings, [1020304,1020304,1020304,1020304], "overapplication groupings");
const [result, order, targets, args, bodies] = m.over_events();
same([result,listValues(order),targets,args,bodies], [1020304,[1,2,3,4,10,90],1,4,1], "overapplication effects");
report.push({phase:"overapplication", groupings:4, values:groupings, order:listValues(order), targets, args, bodies});
same([m.over2_result,listValues(m.over2_events),m.over2_counters], [10,[1,2,3,4,10,90],[1,4,1]], "arity-two overapplication effects");
report.push({phase:"arity-two-overapplication", result:m.over2_result, order:listValues(m.over2_events),
  targets:m.over2_counters[0], args:m.over2_counters[1], bodies:m.over2_counters[2]});
console.log(JSON.stringify({backend:"unchanged-standard-JS", runtime, report}));
