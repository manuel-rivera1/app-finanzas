import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import mongoose from 'mongoose';
import FinanceItem from '../src/models/FinanceItem.js';
import GoalEntry from '../src/models/GoalEntry.js';
import { createAccessToken, requireAuth } from '../src/middleware/auth.js';
import goalRoutes from '../src/routes/goals.js';

process.env.JWT_ACCESS_SECRET = 'test-secret-with-at-least-thirty-two-characters';

const userId = '507f1f77bcf86cd799439011';
const goalId = '507f1f77bcf86cd799439012';
const entryId = '507f1f77bcf86cd799439013';

async function withServer(action) {
  const app = express();
  app.use(express.json(), requireAuth, goalRoutes);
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

const headers = () => ({
  Authorization: `Bearer ${createAccessToken(userId)}`,
  'Content-Type': 'application/json',
});

const payload = overrides => ({
  clientId: 'goal-entry-1',
  operation: 'contribution',
  kind: 'manual',
  amount: 50000,
  date: '2026-11-28',
  note: 'Aporte de ahorro',
  ...overrides,
});

function installSession() {
  const originalStartSession = mongoose.startSession;
  const session = {
    withTransaction: async callback => callback(),
    endSession: async () => {},
  };
  mongoose.startSession = async () => session;
  return () => {
    mongoose.startSession = originalStartSession;
  };
}

const sessionQuery = value => ({ session: async () => value });

test('records an owner-scoped contribution atomically with the goal balance', async () => {
  const restoreSession = installSession();
  const originalFindOne = GoalEntry.findOne;
  const originalCreate = GoalEntry.create;
  const originalUpdate = FinanceItem.findOneAndUpdate;
  let update;
  let created;
  GoalEntry.findOne = async () => null;
  GoalEntry.create = async ([entry], options) => {
    created = { ...entry, _id: entryId };
    assert.ok(options.session);
    return [created];
  };
  FinanceItem.findOneAndUpdate = async (filter, change, options) => {
    update = { filter, change, options };
    return { data: { savedAmount: 150000 }, version: 2 };
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${goalId}/entries`, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({ userId: '507f1f77bcf86cd799439099' })),
      });
      const result = await response.json();

      assert.equal(response.status, 201);
      assert.equal(result.savedAmount, 150000);
      assert.equal(created.userId, userId);
      assert.equal(created.goalId, goalId);
      assert.equal(created.operation, 'contribution');
      assert.equal(update.filter.userId, userId);
      assert.equal(update.filter.type, 'goal');
      assert.equal(update.change.$inc['data.savedAmount'], 50000);
      assert.equal(update.change.$inc.version, 1);
      assert.ok(update.options.session);
    });
  } finally {
    restoreSession();
    GoalEntry.findOne = originalFindOne;
    GoalEntry.create = originalCreate;
    FinanceItem.findOneAndUpdate = originalUpdate;
  }
});

test('rejects a withdrawal greater than the saved balance without creating an entry', async () => {
  const restoreSession = installSession();
  const originalFindOne = GoalEntry.findOne;
  const originalCreate = GoalEntry.create;
  const originalUpdate = FinanceItem.findOneAndUpdate;
  const originalExists = FinanceItem.exists;
  GoalEntry.findOne = async () => null;
  GoalEntry.create = async () => {
    assert.fail('Insufficient funds must not create a ledger entry');
  };
  FinanceItem.findOneAndUpdate = async filter => {
    assert.deepEqual(filter.$expr, { $gte: ['$data.savedAmount', 50000] });
    return null;
  };
  FinanceItem.exists = () => ({
    session: async () => ({ _id: goalId }),
  });

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${goalId}/entries`, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({ operation: 'withdrawal' })),
      });

      assert.equal(response.status, 409);
      assert.equal((await response.json()).error, 'El saldo de la meta es insuficiente');
    });
  } finally {
    restoreSession();
    GoalEntry.findOne = originalFindOne;
    GoalEntry.create = originalCreate;
    FinanceItem.findOneAndUpdate = originalUpdate;
    FinanceItem.exists = originalExists;
  }
});

test('records a withdrawal as an internal goal balance decrease, not an expense', async () => {
  const restoreSession = installSession();
  const originalFindOne = GoalEntry.findOne;
  const originalCreate = GoalEntry.create;
  const originalUpdate = FinanceItem.findOneAndUpdate;
  let savedEntry;
  let savedAmountDelta;
  GoalEntry.findOne = async () => null;
  GoalEntry.create = async ([entry]) => {
    savedEntry = entry;
    return [entry];
  };
  FinanceItem.findOneAndUpdate = async (_filter, update) => {
    savedAmountDelta = update.$inc['data.savedAmount'];
    return { data: { savedAmount: 70000 } };
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${goalId}/entries`, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload({ operation: 'withdrawal', amount: 30000 })),
      });
      const result = await response.json();

      assert.equal(response.status, 201);
      assert.equal(savedAmountDelta, -30000);
      assert.equal(savedEntry.operation, 'withdrawal');
      assert.equal(savedEntry.expense, undefined);
      assert.equal(result.savedAmount, 70000);
    });
  } finally {
    restoreSession();
    GoalEntry.findOne = originalFindOne;
    GoalEntry.create = originalCreate;
    FinanceItem.findOneAndUpdate = originalUpdate;
  }
});

test('audits a goal entry edit by appending a replacement and adjusting only the goal ledger', async () => {
  const restoreSession = installSession();
  const originalFindOne = GoalEntry.findOne;
  const originalCreate = GoalEntry.create;
  const originalEntryUpdate = GoalEntry.findOneAndUpdate;
  const originalGoalUpdate = FinanceItem.findOneAndUpdate;
  const original = {
    _id: entryId,
    userId,
    goalId,
    operation: 'contribution',
    kind: 'manual',
    amount: 50000,
    date: '2026-11-28',
    version: 1,
  };
  let savedEntry;
  let goalDelta;
  GoalEntry.findOne = filter => {
    if (filter.clientId) return Promise.resolve(null);
    return sessionQuery(original);
  };
  GoalEntry.create = async ([entry], options) => {
    assert.ok(options.session);
    savedEntry = { ...entry, _id: '507f1f77bcf86cd799439014' };
    return [savedEntry];
  };
  GoalEntry.findOneAndUpdate = async (filter, update, options) => {
    assert.equal(filter.version, 1);
    assert.equal(update.$set.supersededBy, savedEntry._id);
    assert.ok(options.session);
    return original;
  };
  FinanceItem.findOneAndUpdate = async (_filter, update, options) => {
    goalDelta = update.$inc['data.savedAmount'];
    assert.ok(options.session);
    return { data: { savedAmount: 70000 } };
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${goalId}/entries/${entryId}`, {
        method: 'PUT',
        headers: headers(),
        body: JSON.stringify(payload({
          clientId: 'goal-entry-edit-1',
          amount: 70000,
          baseVersion: 1,
        })),
      });
      const result = await response.json();

      assert.equal(response.status, 200);
      assert.equal(goalDelta, 20000);
      assert.equal(savedEntry.supersedes, entryId);
      assert.equal(result.savedAmount, 70000);
    });
  } finally {
    restoreSession();
    GoalEntry.findOne = originalFindOne;
    GoalEntry.create = originalCreate;
    GoalEntry.findOneAndUpdate = originalEntryUpdate;
    FinanceItem.findOneAndUpdate = originalGoalUpdate;
  }
});

test('reverses a contribution with an auditable compensating ledger entry', async () => {
  const restoreSession = installSession();
  const originalFindOne = GoalEntry.findOne;
  const originalCreate = GoalEntry.create;
  const originalEntryUpdate = GoalEntry.findOneAndUpdate;
  const originalGoalUpdate = FinanceItem.findOneAndUpdate;
  const original = {
    _id: entryId,
    userId,
    goalId,
    operation: 'contribution',
    kind: 'manual',
    amount: 50000,
    date: '2026-11-28',
    version: 1,
  };
  let savedEntry;
  let goalDelta;
  GoalEntry.findOne = filter => {
    if (filter.clientId || filter.reversalOf) return Promise.resolve(null);
    return sessionQuery(original);
  };
  GoalEntry.create = async ([entry], options) => {
    assert.ok(options.session);
    savedEntry = { ...entry, _id: '507f1f77bcf86cd799439014' };
    return [savedEntry];
  };
  GoalEntry.findOneAndUpdate = async (_filter, update, options) => {
    assert.equal(update.$set.reversedBy, savedEntry._id);
    assert.ok(options.session);
    return original;
  };
  FinanceItem.findOneAndUpdate = async (_filter, update, options) => {
    goalDelta = update.$inc['data.savedAmount'];
    assert.ok(options.session);
    return { data: { savedAmount: 50000 } };
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(
        `${baseUrl}/${goalId}/entries/${entryId}/reverse`,
        {
          method: 'POST',
          headers: headers(),
          body: JSON.stringify({
            clientId: 'goal-entry-reversal-1',
            baseVersion: 1,
            date: '2026-11-28',
            note: 'Corrección autorizada',
          }),
        },
      );
      const result = await response.json();

      assert.equal(response.status, 201);
      assert.equal(goalDelta, -50000);
      assert.equal(savedEntry.operation, 'withdrawal');
      assert.equal(savedEntry.reversalOf, entryId);
      assert.equal(result.savedAmount, 50000);
    });
  } finally {
    restoreSession();
    GoalEntry.findOne = originalFindOne;
    GoalEntry.create = originalCreate;
    GoalEntry.findOneAndUpdate = originalEntryUpdate;
    FinanceItem.findOneAndUpdate = originalGoalUpdate;
  }
});

test('returns the original result for a repeated idempotency key', async () => {
  const originalFindOne = GoalEntry.findOne;
  const originalUpdate = FinanceItem.findOneAndUpdate;
  const existing = { _id: entryId, goalId, clientId: 'goal-entry-1' };
  GoalEntry.findOne = async filter => {
    assert.deepEqual(filter, { userId, clientId: 'goal-entry-1' });
    return existing;
  };
  FinanceItem.findOneAndUpdate = async () => {
    assert.fail('An idempotent retry must not update the goal twice');
  };

  try {
    await withServer(async baseUrl => {
      const response = await fetch(`${baseUrl}/${goalId}/entries`, {
        method: 'POST',
        headers: headers(),
        body: JSON.stringify(payload()),
      });

      assert.equal(response.status, 200);
      assert.equal((await response.json()).entry._id, entryId);
    });
  } finally {
    GoalEntry.findOne = originalFindOne;
    FinanceItem.findOneAndUpdate = originalUpdate;
  }
});

test('validates amount and calendar date before opening a database transaction', async () => {
  const originalStartSession = mongoose.startSession;
  mongoose.startSession = async () => {
    assert.fail('Invalid input must not start a transaction');
  };

  try {
    await withServer(async baseUrl => {
      for (const body of [
        payload({ amount: 0 }),
        payload({ amount: 1.5 }),
        payload({ date: '2026-02-30' }),
      ]) {
        const response = await fetch(`${baseUrl}/${goalId}/entries`, {
          method: 'POST',
          headers: headers(),
          body: JSON.stringify(body),
        });
        assert.equal(response.status, 400);
      }
    });
  } finally {
    mongoose.startSession = originalStartSession;
  }
});
