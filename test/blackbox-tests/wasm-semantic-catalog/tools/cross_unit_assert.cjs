// Generated-only ordinary-CJS assertions for two cross-unit families.
const assert = require('node:assert/strict');
const path = require('node:path');
const usage = 'usage: cross_unit_assert.cjs module-init|global-categories JS_DIRECTORY1 JS_DIRECTORY2';
if (process.argv.length !== 5) throw new Error(usage);
const [kind, providerDir, consumerDir] = process.argv.slice(2);
const load = (directory, name) => require(path.resolve(directory, name + '.js'));
if (kind === 'module-init') {
  const provider = load(providerDir, 'module_init_provider');
  const consumer = load(consumerDir, 'module_init_consumer');
  // Ordinary Melange/JS mutation of a typed ref, not emulated Wasm mutation.
  assert.deepEqual(consumer.trace, [11, 16, [11, 'ready']]);
  assert.equal(provider.mutable_start.contents, 16);
  assert.deepEqual(provider.provider_trace, [11, 'ready']);
  process.stdout.write(JSON.stringify({trace: consumer.trace, provider_after: provider.mutable_start.contents, provider_trace: provider.provider_trace}) + '\n');
} else if (kind === 'global-categories') {
  const provider = load(providerDir, 'global_categories');
  const consumer = load(consumerDir, 'global_category_step');
  assert.equal(provider.value.contents, 12);
  const fields = provider.$$global._0;
  assert.deepEqual(fields.atomic, [2, 4]);
  assert.equal(fields.integer, 6);
  assert.equal(fields.pointer.contents, 5);
  assert.equal(fields.unboxed, 10);
  assert.equal(fields.float, 15.5);
  assert.deepEqual(consumer.trace, [12, 2, 4, 6, 5, 15, 10]);
  process.stdout.write(JSON.stringify({trace: consumer.trace, float: fields.float, original: provider.trace}) + '\n');
} else throw new Error(usage);
