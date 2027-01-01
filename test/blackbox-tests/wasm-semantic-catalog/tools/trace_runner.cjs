#!/usr/bin/env node
'use strict';
// Host adapter, not an implementation of a Wasm runtime. The caller supplies
// NODE_PATH=MELANGE_ROOT/node_modules for generated require('melange.js/...').
const fs = require('node:fs');
const path = require('node:path');
function canonical(value, seen = new Set()) {
  if (value === undefined) return { undefined: true };
  if (typeof value === 'number' && !Number.isFinite(value)) return { number: String(value) };
  if (typeof value === 'bigint') return { bigint: String(value) };
  if (value && typeof value === 'object') {
    if (seen.has(value)) return { cycle: true };
    seen.add(value);
    if (Array.isArray(value)) return value.map(item => canonical(item, seen));
    if (ArrayBuffer.isView(value)) return { bytes: Array.from(value) };
    const result = {};
    for (const key of Object.keys(value).sort()) result[key] = canonical(value[key], seen);
    return result;
  }
  return value;
}
try {
  if (process.argv.length < 4 || process.argv.length > 5) {
    throw new Error('usage: node trace_runner.cjs FILE.js MODULE_NAME [EXPORT]');
  }
  const file = path.resolve(process.argv[2]);
  const name = process.argv[3];
  const exportName = process.argv[4] || 'trace';
  const runtimeRoot = process.env.MELANGE_RUNTIME_ROOT;
  if (!runtimeRoot || !fs.existsSync(path.join(runtimeRoot, 'node_modules', 'melange.js'))) {
    throw new Error('MELANGE_RUNTIME_ROOT must name a checkout with node_modules/melange.js');
  }
  const exported = require(file);
  let trace = exported[exportName];
  if (typeof trace === 'function' && name.includes('lazy')) trace = trace();
  process.stdout.write(JSON.stringify({ file, module: name, trace: canonical(trace) }) + '\n');
} catch (error) {
  process.stdout.write(JSON.stringify({
    module: process.argv[3], fatal: { name: error.name, message: error.message }
  }) + '\n');
  process.exitCode = 1;
}
