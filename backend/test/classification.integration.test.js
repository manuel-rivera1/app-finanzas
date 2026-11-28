import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import express from 'express';
import mongoose from 'mongoose';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { createAccessToken, requireAuth } from '../src/middleware/auth.js';
import ClassificationRecord from '../src/models/ClassificationRecord.js';
import Movement from '../src/models/Movement.js';
import FinanceItem from '../src/models/FinanceItem.js';
import MovementConflict from '../src/models/MovementConflict.js';
import classification from '../src/routes/classification.js';
import movements from '../src/routes/movements.js';
import finance from '../src/routes/finance.js';

process.env.JWT_ACCESS_SECRET = 'test-secret-with-at-least-thirty-two-characters';

const owner = new mongoose.Types.ObjectId().toString();
const otherUser = new mongoose.Types.ObjectId().toString();
let database;
let server;
let baseUrl;

before(async () => {
  database = await MongoMemoryServer.create();
  await mongoose.connect(database.getUri('financontrol_classification_test'));
  await Promise.all([ClassificationRecord.init(), Movement.init(), MovementConflict.init(), FinanceItem.init()]);
  const app = express();
  app.use(express.json(), requireAuth);
  app.use('/movements', movements);
  app.use('/finance', finance);
  app.use(classification);
  server = await new Promise(resolve => {
    const listener = app.listen(0, '127.0.0.1', () => resolve(listener));
  });
  baseUrl = `http://127.0.0.1:${server.address().port}`;
}, { timeout: 180000 });

after(async () => {
  if (server) await new Promise(resolve => server.close(resolve));
  await mongoose.disconnect();
  await database?.stop();
});

function list(kind, user = owner) {
  return fetch(`${baseUrl}/${kind}`, {
    headers: { Authorization: `Bearer ${createAccessToken(user)}` },
  });
}

function put(path, body, user = owner) {
  return fetch(`${baseUrl}/${path}`, {
    method: 'PUT',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${createAccessToken(user)}`,
    },
    body: JSON.stringify(body),
  });
}

test('classification snapshots authenticate, isolate users and validate contact fields', async () => {
  const path = 'contacts/contact-1';
  const data = {
    name: ' Contacto de prueba ',
    alias: ' Alias ',
    institution: 'nequi',
    category: 'Vivienda',
    note: ' Nota privada de prueba ',
    archived: false,
  };
  const write = { baseVersion: 0, mutationId: 'contact-create', data };
  const unauthorized = await fetch(`${baseUrl}/contacts`);
  assert.equal(unauthorized.status, 401);
  const invalid = await put(path, {
    ...write,
    data: { ...data, notificationText: 'Texto de notificación de prueba' },
  });
  assert.equal(invalid.status, 400);
  const invalidOwner = await put(path, { ...write, userId: otherUser });
  assert.equal(invalidOwner.status, 400);
  const invalidId = await put('contacts/contact-1%0A', write);
  assert.equal(invalidId.status, 400);

  const created = await put(path, write);
  const record = {
    id: 'contact-1',
    version: 1,
    deleted: false,
    data: {
      ...data,
      name: data.name.trim(),
      alias: data.alias.trim(),
      note: data.note.trim(),
    },
  };
  assert.equal(created.status, 201);
  assert.equal(created.headers.get('cache-control'), 'no-store');
  assert.deepEqual(await created.json(), record);
  const replay = await put(path, write);
  assert.equal(replay.status, 200);
  assert.deepEqual(await replay.json(), record);

  const foreignUpdate = await put(path, { ...write, baseVersion: 1 }, otherUser);
  assert.equal(foreignUpdate.status, 409);
  assert.equal((await foreignUpdate.json()).current, null);
  assert.deepEqual(await (await list('contacts', otherUser)).json(), []);
  const otherRecord = await put(path, { ...write, data: { name: 'Otro contacto' } }, otherUser);
  assert.equal(otherRecord.status, 201);
  assert.deepEqual(await (await list('contacts')).json(), [record]);

  const deleted = await put(path, { baseVersion: 1, mutationId: 'contact-delete', data: null });
  const tombstone = { id: 'contact-1', version: 2, deleted: true, data: null };
  assert.equal(deleted.status, 200);
  assert.deepEqual(await deleted.json(), tombstone);
  assert.deepEqual(await (await list('contacts')).json(), [tombstone]);
  assert.equal((await (await list('contacts', otherUser)).json())[0].data.name, 'Otro contacto');
});

test('rules enforce scopes, concurrent versions and durable tombstones', async () => {
  const path = 'rules/rule-1';
  const write = {
    baseVersion: 0,
    mutationId: 'rule-create',
    data: {
      recipientId: 'contact-1',
      reason: ' Arriendo ',
      category: 'Vivienda',
      mode: 'remember',
    },
  };
  const ambiguous = await put(path, {
    ...write,
    data: { ...write.data, merchant: 'Comercio' },
  });
  assert.equal(ambiguous.status, 400);
  const missingScope = await put(path, {
    ...write,
    data: { category: 'Vivienda', mode: 'remember' },
  });
  assert.equal(missingScope.status, 400);

  const concurrentCreate = await Promise.all([put(path, write), put(path, write)]);
  assert.deepEqual(concurrentCreate.map(response => response.status).sort(), [200, 201]);
  const original = await concurrentCreate[0].json();
  assert.equal(original.data.reason, 'Arriendo');
  assert.equal(original.data.merchant, '');
  assert.deepEqual(await concurrentCreate[1].json(), original);

  const edits = ['edit-1', 'edit-2'].map(mutationId => ({
    baseVersion: 1,
    mutationId,
    data: { ...original.data, category: mutationId, mode: 'alwaysAsk' },
  }));
  const edited = await Promise.all(edits.map(edit => put(path, edit)));
  assert.deepEqual(edited.map(response => response.status).sort(), [200, 409]);
  const accepted = edited.findIndex(response => response.status === 200);
  const current = await edited[accepted].json();
  assert.equal(current.version, 2);
  assert.deepEqual((await edited[1 - accepted].json()).current, current);
  const editReplay = await put(path, edits[accepted]);
  assert.equal(editReplay.status, 200);
  assert.deepEqual(await editReplay.json(), current);
  const reusedMutation = await put(path, { ...edits[accepted], data: original.data });
  assert.equal(reusedMutation.status, 409);

  const remove = { baseVersion: current.version, mutationId: 'rule-delete', data: null };
  const removed = await put(path, remove);
  assert.equal(removed.status, 200);
  const tombstone = { id: 'rule-1', version: 3, deleted: true, data: null };
  assert.deepEqual(await removed.json(), tombstone);
  const lateCreate = await put(path, write);
  assert.equal(lateCreate.status, 409);
  assert.deepEqual((await lateCreate.json()).current, tombstone);
  const deleteReplay = await put(path, remove);
  assert.equal(deleteReplay.status, 200);
  assert.deepEqual(await deleteReplay.json(), tombstone);
  assert.deepEqual(await (await list('rules')).json(), [tombstone]);

  const recreated = await put(path, {
    ...write,
    baseVersion: 3,
    mutationId: 'explicit-restore',
  });
  assert.equal(recreated.status, 200);
  assert.deepEqual(await recreated.json(), { ...original, version: 4 });
});

test('movement recipient and reason survive older edits and remain in conflict snapshots', async () => {
  const movement = {
    title: 'Movimiento de prueba',
    category: 'Vivienda',
    amount: 20000,
    income: false,
    date: '2026-09-15',
  };
  const created = await fetch(`${baseUrl}/movements`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${createAccessToken(owner)}`,
    },
    body: JSON.stringify({
      ...movement,
      clientUpdatedAt: '2026-09-15T10:00:00.000Z',
      contactId: 'contact-offline',
      reason: ' Arriendo ',
    }),
  });
  assert.equal(created.status, 201);
  const record = await created.json();
  assert.equal(record.contactId, 'contact-offline');
  assert.equal(record.reason, 'Arriendo');
  const path = `movements/${record._id}`;

  const legacyEdit = await put(path, {
    ...movement,
    title: 'Editado por una versión anterior',
    baseVersion: 1,
    clientUpdatedAt: '2026-09-15T11:00:00.000Z',
  });
  assert.equal(legacyEdit.status, 200);
  const legacyRecord = await legacyEdit.json();
  assert.equal(legacyRecord.contactId, 'contact-offline');
  assert.equal(legacyRecord.reason, 'Arriendo');
  const invalid = await put(path, { ...movement, contactId: { $ne: null } });
  assert.equal(invalid.status, 400);

  const concurrentEdit = await put(path, {
    ...movement,
    baseVersion: 1,
    clientUpdatedAt: '2026-09-15T12:00:00.000Z',
    contactId: null,
    reason: '',
  });
  assert.equal(concurrentEdit.status, 200);
  const current = await concurrentEdit.json();
  assert.equal(current._conflictResolved, 'local');
  assert.equal(current.contactId, null);
  assert.equal(current.reason, '');
  const conflictList = await (await list(`${path}/conflicts`)).json();
  assert.equal(conflictList.length, 1);
  assert.equal(conflictList[0].payload.contactId, 'contact-offline');
  assert.equal(conflictList[0].payload.reason, 'Arriendo');
});

test('replaying a CSV creation preserves the version edited on another device', async () => {
  const path = new URL('/movements', baseUrl);
  const post = body => fetch(path, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: 'Bearer ' + createAccessToken(owner),
    },
    body: JSON.stringify(body),
  });
  const movement = {
    clientId: 'csv_' + 'x'.repeat(43) + '_2',
    title: 'Importación de prueba',
    category: 'Vivienda',
    amount: 20000,
    income: false,
    date: '2026-09-15',
    clientUpdatedAt: '2026-09-15T10:00:00.000Z',
  };
  const created = await post(movement);
  assert.equal(created.status, 201);
  const record = await created.json();
  const edited = await put('movements/' + record._id, {
    ...movement,
    amount: 25000,
    baseVersion: 1,
    clientUpdatedAt: '2026-09-15T11:00:00.000Z',
  });
  assert.equal(edited.status, 200);
  const replay = await post({
    ...movement,
    clientUpdatedAt: '2026-09-16T10:00:00.000Z',
  });
  assert.equal(replay.status, 200);
  const existing = await replay.json();
  assert.equal(existing._id, record._id);
  assert.equal(existing._importAlreadyExists, true);
  assert.equal(existing.version, 2);
  assert.equal(existing.amount, 25000);
});


// Shares the existing isolated MongoDB process; never uses Atlas production.
test('versioned finance writes are idempotent, owner-scoped and preserve tombstones', async () => {
  const request = (path, method = 'GET', body, user = owner) =>
    fetch(`${baseUrl}/finance/${path}`, {
      method,
      headers: {
        Authorization: `Bearer ${createAccessToken(user)}`,
        'Content-Type': 'application/json',
      },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
  const draft = {
    clientId: 'draft-versioned-test',
    data: { name: 'Presupuesto de prueba', amount: 10000, period: 'weekly', startsOn: '2026-11-28' },
  };
  const created = await request('budget/versioned', 'POST', draft);
  assert.equal(created.status, 201);
  assert.equal(created.headers.get('x-financontrol-finance-protocol'), '1');
  const record = await created.json();
  assert.equal(record.version, 1);
  const replayCreate = await request('budget/versioned', 'POST', draft);
  assert.equal(replayCreate.status, 200);
  assert.equal((await replayCreate.json())._id, record._id);
  const path = `budget/${record._id}/versioned`;
  assert.equal((await request('budget/versioned', 'POST', { data: draft.data })).status, 400);
  assert.equal((await request(path, 'PUT', { data: draft.data })).status, 400);
  const edit = { baseVersion: 1, mutationId: 'edit-1', data: { ...draft.data, amount: 20000 } };
  assert.equal((await request(path, 'PUT', edit, otherUser)).status, 404);
  const edited = await request(path, 'PUT', edit);
  assert.equal(edited.status, 200);
  assert.equal((await edited.json()).version, 2);
  const replayEdit = await request(path, 'PUT', edit);
  assert.equal(replayEdit.status, 200);
  assert.equal((await replayEdit.json()).version, 2);
  const stale = await request(path, 'PUT', { ...edit, mutationId: 'edit-2' });
  assert.equal(stale.status, 409);
  assert.equal((await stale.json()).current.data.amount, 20000);
  assert.equal((await request(path, 'PUT', { ...edit, data: draft.data })).status, 409);
  assert.equal((await request(path, 'DELETE', { baseVersion: 1, mutationId: 'delete-old' })).status, 409);
  assert.equal((await request(path, 'DELETE', { baseVersion: 2, mutationId: 'delete-1' }, otherUser)).status, 404);
  const remove = { baseVersion: 2, mutationId: 'delete-1' };
  assert.equal((await request(path, 'DELETE', remove)).status, 204);
  assert.equal((await request(path, 'DELETE', remove)).status, 204);
  const visible = await (await request('budget')).json();
  assert.equal(visible.some(item => item._id === record._id), false);
  const tombstones = await (await request('budget?sync=true')).json();
  const deleted = tombstones.find(item => item._id === record._id);
  assert.equal(deleted.version, 3);
  assert.ok(deleted.deletedAt);
  assert.equal((await request(path, 'PUT', { ...edit, baseVersion: 3, mutationId: 'resurrect' })).status, 409);
  const foreign = await (await request('budget?sync=true', 'GET', undefined, otherUser)).json();
  assert.equal(foreign.some(item => item._id === record._id), false);
});
