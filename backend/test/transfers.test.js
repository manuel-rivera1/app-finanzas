import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import FinanceItem from '../src/models/FinanceItem.js';
import Transfer from '../src/models/Transfer.js';
import { createAccessToken, requireAuth } from '../src/middleware/auth.js';
import transferRoutes from '../src/routes/transfers.js';

process.env.JWT_ACCESS_SECRET = 'test-secret-with-at-least-thirty-two-characters';

const userId = '507f1f77bcf86cd799439011';
const sourceId = '507f1f77bcf86cd799439012';
const destinationId = '507f1f77bcf86cd799439013';
const transferId = '507f1f77bcf86cd799439014';

async function withServer(action) {
  const app = express();
  app.use(express.json(), requireAuth, transferRoutes);
  const server = await new Promise(resolve => {
    const listener = app.listen(0, '127.0.0.1', () => resolve(listener));
  });
  try {
    const address = server.address();
    await action(`http://127.0.0.1:${address.port}`);
  } finally {
    await new Promise((resolve, reject) => {
      server.close(error => (error ? reject(error) : resolve()));
    });
  }
}

function installAccountLookup({ source = true, destination = true } = {}) {
  const original = FinanceItem.findOne;
  const lookups = [];
  FinanceItem.findOne = async filter => {
    lookups.push(filter);
    if (filter._id === sourceId) {
      return source ? { data: { archived: false } } : null;
    }
    if (filter._id === destinationId) {
      return destination ? { data: { archived: false } } : null;
    }
    return null;
  };
  return {
    lookups,
    restore: () => {
      FinanceItem.findOne = original;
    },
  };
}

const headers = () => ({
  Authorization: `Bearer ${createAccessToken(userId)}`,
  'Content-Type': 'application/json',
});

const payload = overrides => ({
  sourceAccountId: sourceId,
  destinationAccountId: destinationId,
  amount: 100000,
  fee: 1000,
  description: 'Traslado entre cuentas propias',
  date: '2026-11-28',
  ...overrides,
});

test('creates an owner-scoped transfer with a separate fee and idempotency key', async () => {
  const accountStub = installAccountLookup();
  const originalFindOne = Transfer.findOne;
  const originalCreate = Transfer.create;
  let created;
  let idempotencyFilter;
  Transfer.findOne = async filter => {
    idempotencyFilter = filter;
    return null;
  };
  Transfer.create = async document => {
    created = document;
    return { ...document, _id: transferId, version: 1 };
  };

  try {
    await withServer(async baseUrl => {
      const body = payload({ clientId: 'offline-transfer-1', userId: 'bad-owner' });
      const response = await fetch(baseUrl, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(body),
      });
      const result = await response.json();

      assert.equal(response.status, 201);
      assert.equal(created.userId, userId);
      assert.equal(created.clientId, 'offline-transfer-1');
      assert.equal(created.amount, 100000);
      assert.equal(created.fee, 1000);
      assert.deepEqual(idempotencyFilter, {
        userId,
        clientId: 'offline-transfer-1',
      });
      assert.equal(result.income, undefined);
      assert.equal(result.expense, undefined);
      assert.equal(accountStub.lookups.length, 2);
    });
  } finally {
    accountStub.restore();
    Transfer.findOne = originalFindOne;
    Transfer.create = originalCreate;
  }
});

test('rejects same-account, unsafe amount and accounts not owned by the user', async () => {
  const accountStub = installAccountLookup({ destination: false });
  const originalCreate = Transfer.create;
  let createCalled = false;
  Transfer.create = async () => {
    createCalled = true;
  };

  try {
    await withServer(async baseUrl => {
      const sameAccount = await fetch(baseUrl, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({ destinationAccountId: sourceId })),
      });
      const sameAccountDifferentCase = await fetch(baseUrl, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({
          sourceAccountId: sourceId.toUpperCase(),
          destinationAccountId: sourceId,
        })),
      });
      const fractionalAmount = await fetch(baseUrl, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({ amount: 1000.5 })),
      });
      const foreignAccount = await fetch(baseUrl, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload()),
      });

      assert.equal(sameAccount.status, 400);
      assert.equal(sameAccountDifferentCase.status, 400);
      assert.equal(fractionalAmount.status, 400);
      assert.equal(foreignAccount.status, 400);
      assert.equal(createCalled, false);
      assert.equal(accountStub.lookups.at(-1).userId, userId);
    });
  } finally {
    accountStub.restore();
    Transfer.create = originalCreate;
  }
});

test('returns an existing transfer for a repeated client id without duplicating it', async () => {
  const accountStub = installAccountLookup();
  const originalFindOne = Transfer.findOne;
  const originalCreate = Transfer.create;
  const existing = { _id: transferId, userId, clientId: 'same-request' };
  let creates = 0;
  Transfer.findOne = async () => existing;
  Transfer.create = async () => {
    creates++;
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(baseUrl, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({ clientId: 'same-request' })),
      });

      assert.equal(response.status, 200);
      assert.equal((await response.json())._id, transferId);
      assert.equal(creates, 0);
    });
  } finally {
    accountStub.restore();
    Transfer.findOne = originalFindOne;
    Transfer.create = originalCreate;
  }
});

test('updates with optimistic concurrency and rejects stale versions', async () => {
  const accountStub = installAccountLookup();
  const originalUpdate = Transfer.findOneAndUpdate;
  const originalFind = Transfer.findOne;
  let updateFilter;
  Transfer.findOneAndUpdate = async (filter, update) => {
    updateFilter = filter;
    assert.equal(update.$inc.version, 1);
    return null;
  };
  Transfer.findOne = async () => ({ _id: transferId, version: 3 });

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${transferId}`, {
        method: 'PUT',
        headers: headers(),
        body: JSON.stringify(payload({ baseVersion: 2, amount: 90000 })),
      });

      assert.equal(response.status, 409);
      assert.equal((await response.json()).current.version, 3);
      assert.equal(updateFilter.version, 2);
      assert.equal(updateFilter.userId, userId);
    });
  } finally {
    accountStub.restore();
    Transfer.findOneAndUpdate = originalUpdate;
    Transfer.findOne = originalFind;
  }
});

test('updates a transfer in one atomic versioned write', async () => {
  const accountStub = installAccountLookup();
  const originalUpdate = Transfer.findOneAndUpdate;
  let saved;
  Transfer.findOneAndUpdate = async (filter, update, options) => {
    saved = { filter, update, options };
    return { _id: transferId, version: 5, amount: 90000, fee: 0 };
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${transferId}`, {
        method: 'PUT',
        headers: headers(),
        body: JSON.stringify(payload({ baseVersion: 4, amount: 90000, fee: 0 })),
      });

      assert.equal(response.status, 200);
      assert.equal((await response.json()).version, 5);
      assert.equal(saved.filter.version, 4);
      assert.equal(saved.filter.userId, userId);
      assert.equal(saved.update.$set.amount, 90000);
      assert.equal(saved.update.$set.fee, 0);
      assert.equal(saved.update.$inc.version, 1);
      assert.deepEqual(saved.options, { new: true, runValidators: true });
    });
  } finally {
    accountStub.restore();
    Transfer.findOneAndUpdate = originalUpdate;
  }
});

test('soft deletion removes a transfer from balance-active queries', async () => {
  const originalUpdate = Transfer.findOneAndUpdate;
  let filter;
  let update;
  Transfer.findOneAndUpdate = async (requestFilter, requestUpdate) => {
    filter = requestFilter;
    update = requestUpdate;
    return { _id: transferId };
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${transferId}`, {
        method: 'DELETE',
        headers: headers(),
      });

      assert.equal(response.status, 204);
      assert.equal(filter.userId, userId);
      assert.equal(filter.deletedAt, null);
      assert.equal(filter.reversedAt, null);
      assert.ok(update.$set.deletedAt instanceof Date);
      assert.equal(update.$inc.version, 1);
    });
  } finally {
    Transfer.findOneAndUpdate = originalUpdate;
  }
});

test('reversal is idempotent and a reversed transfer cannot be deleted as active', async () => {
  const originalUpdate = Transfer.findOneAndUpdate;
  const originalFind = Transfer.findOne;
  const reversed = { _id: transferId, userId, reversedAt: new Date(), version: 2 };
  let updateCalls = 0;
  Transfer.findOneAndUpdate = async () => {
    updateCalls++;
    return null;
  };
  Transfer.findOne = async () => reversed;

  try {
    await withServer(async baseUrl => {
      const firstReverse = await fetch(`${baseUrl}/${transferId}/reverse`, {
        method: 'POST',
        headers: headers(),
      });
      const deleteReversed = await fetch(`${baseUrl}/${transferId}`, {
        method: 'DELETE',
        headers: headers(),
      });

      assert.equal(firstReverse.status, 200);
      assert.equal(deleteReversed.status, 409);
      assert.equal(updateCalls, 2);
    });
  } finally {
    Transfer.findOneAndUpdate = originalUpdate;
    Transfer.findOne = originalFind;
  }
});
