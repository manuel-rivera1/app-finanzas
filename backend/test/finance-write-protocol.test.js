import assert from 'node:assert/strict';
import test from 'node:test';
import { mutation, mutationFields, isReplay } from '../src/financeWriteProtocol.js';

test('finance write protocol preserves legacy requests and rejects incomplete versions', () => {
  assert.equal(mutation({ data: {} }, 'update'), null);
  for (const body of [
    { baseVersion: 1 }, { mutationId: 'a' }, { baseVersion: 0, mutationId: 'a' },
    { baseVersion: 1.2, mutationId: 'a' }, { baseVersion: Number.MAX_SAFE_INTEGER, mutationId: 'a' },
    { baseVersion: '1', mutationId: 'a' }, { baseVersion: 1, mutationId: '$field' },
    { baseVersion: 1, mutationId: 'x'.repeat(65) },
  ]) assert.equal(mutation(body, 'update'), false);
  assert.deepEqual(mutationFields(null), {});
});

test('finance write replay binds version, mutation identifier, action and exact payload', () => {
  const body = { baseVersion: 3, mutationId: 'test-123', data: { name: 'Mercado', amount: 1000 } };
  const write = mutation(body, 'update');
  const current = { version: 4, ...mutationFields(write) };
  assert.equal(isReplay(current, mutation(body, 'update')), true);
  assert.equal(isReplay({ ...current, version: 5 }, write), false);
  assert.equal(isReplay({ ...current, lastMutationId: 'other' }, write), false);
  assert.equal(isReplay(current, mutation({ ...body, data: { ...body.data, amount: 2000 } }, 'update')), false);
  assert.equal(isReplay(current, mutation(body, 'delete')), false);
  assert.equal(isReplay(null, write), false);
});

test('finance delete receipts recognize retries but not stale mutations', () => {
  const write = mutation({ baseVersion: 8, mutationId: 'delete-1' }, 'delete');
  const current = { version: 9, deletedAt: new Date(), ...mutationFields(write) };
  assert.equal(isReplay(current, write), true);
  assert.equal(isReplay(current, mutation({ baseVersion: 7, mutationId: 'delete-1' }, 'delete')), false);
  assert.equal(isReplay(current, mutation({ baseVersion: 8, mutationId: 'delete-2' }, 'delete')), false);
});
