/**
 * Tests for the shared `ctx` helpers (core_network/assets/source_ctx.js), the
 * file the app injects before every source script.
 *
 * How to run: `cd module/domain/domain_manga/script_test && npm ci && npm test`.
 */
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { loadSource } from './lib/load_source.mjs';

const { createSourceCtx } = loadSource('manga-katana.js');
const { absUrl } = createSourceCtx({ doc: null, baseUrl: 'https://site.example' });

test('absUrl gives null for blank text', () => {
  assert.equal(absUrl(''), null);
  assert.equal(absUrl('  '), null);
  assert.equal(absUrl(null), null);
  assert.equal(absUrl(undefined), null);
  assert.equal(absUrl('/a'), 'https://site.example/a');
});

test('absUrl still throws for an address that is not valid', () => {
  assert.throws(() => absUrl('http://'), (err) => err.fromHarness === true);
});
