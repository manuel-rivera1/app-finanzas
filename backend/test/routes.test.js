import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import bcrypt from 'bcryptjs';
import authRoutes from '../src/routes/auth.js';
import { createAccessToken, requireAuth } from '../src/middleware/auth.js';
import Movement from '../src/models/Movement.js';
import MovementConflict from '../src/models/MovementConflict.js';
import FinanceItem from '../src/models/FinanceItem.js';
import Session from '../src/models/Session.js';
import User from '../src/models/User.js';
import financeRoutes from '../src/routes/finance.js';
import movementRoutes from '../src/routes/movements.js';

process.env.JWT_ACCESS_SECRET = 'test-secret-with-at-least-thirty-two-characters';

async function withServer(app, action) {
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

test('registration hashes passwords and creates a user-scoped session', async () => {
  const originalCreateUser = User.create;
  const originalCreateSession = Session.create;
  let createdUser;
  let createdSession;
  const createdUserId = '507f1f77bcf86cd799439011';
  User.create = async document => {
    createdUser = document;
    return {
      id: createdUserId,
      email: document.email,
    };
  };
  Session.create = async document => {
    createdSession = document;
    return document;
  };

  const app = express();
  app.use(express.json(), authRoutes);
  try {
    await withServer(app, async baseUrl => {
      const response = await fetch(`${baseUrl}/register`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: 'Person@example.com',
          password: 'a-strong-password',
        }),
      });
      const body = await response.json();

      assert.equal(response.status, 201);
      assert.equal(createdUser.email, 'person@example.com');
      assert.notEqual(createdUser.passwordHash, 'a-strong-password');
      assert.equal(
        await bcrypt.compare('a-strong-password', createdUser.passwordHash),
        true,
      );
      assert.equal(createdSession.userId, createdUserId);
      assert.match(createdSession.tokenHash, /^[a-f0-9]{64}$/);
      assert.equal(typeof body.accessToken, 'string');
      assert.equal(typeof body.refreshToken, 'string');
      assert.equal(body.user.email, 'person@example.com');
      assert.equal(JSON.stringify(body).includes(createdUser.passwordHash), false);
    });
  } finally {
    User.create = originalCreateUser;
    Session.create = originalCreateSession;
  }
});

test('movement reads and writes are scoped to the authenticated user', async () => {
  const originalFind = Movement.find;
  const originalFindOne = Movement.findOne;
  const originalUpdate = Movement.findOneAndUpdate;
  const originalDelete = Movement.findOneAndDelete;
  const ownerId = '507f1f77bcf86cd799439011';
  const otherMovementId = '507f1f77bcf86cd799439012';
  let findFilter;
  let findOneFilter;
  const updateFilters = [];
  let lookupCount = 0;
  Movement.findOne = filter => {
    findOneFilter = filter;
    lookupCount++;
    if (lookupCount === 1) {
      return {
        id: otherMovementId,
        _id: otherMovementId,
        userId: ownerId,
        version: 1,
        clientUpdatedAt: new Date('2026-01-15T12:00:00.000Z'),
        deletedAt: null,
        title: 'Arriendo',
        category: 'Vivienda',
        amount: 100000,
        income: false,
        date: '2026-01-15',
      };
    }
    if (lookupCount === 2) return null;
    return { select: async () => null };
  };
  Movement.find = filter => {
    findFilter = filter;
    return { sort: async () => [] };
  };
  Movement.findOneAndUpdate = async filter => {
    updateFilters.push(filter);
    return null;
  };

  const app = express();
  app.use(express.json(), requireAuth, movementRoutes);
  const headers = {
    Authorization: `Bearer ${createAccessToken(ownerId)}`,
    'Content-Type': 'application/json',
  };
  try {
    await withServer(app, async baseUrl => {
      const listResponse = await fetch(baseUrl, { headers });
      assert.equal(listResponse.status, 200);
      assert.deepEqual(findFilter, { userId: ownerId, deletedAt: null });

      const movement = {
        title: 'Arriendo',
        category: 'Vivienda',
        amount: 100000,
        income: false,
        date: '2026-01-15',
      };
      const updateResponse = await fetch(`${baseUrl}/${otherMovementId}`, {
        method: 'PUT',
        headers,
        body: JSON.stringify(movement),
      });
      const deleteResponse = await fetch(`${baseUrl}/${otherMovementId}`, {
        method: 'DELETE',
        headers,
      });

      assert.equal(updateResponse.status, 404);
      assert.equal(deleteResponse.status, 404);
      assert.deepEqual(findOneFilter, {
        _id: otherMovementId,
        userId: ownerId,
      });
      assert.deepEqual(
        updateFilters.find(filter => filter.version === 1),
        {
        _id: otherMovementId,
        userId: ownerId,
        version: 1,
        deletedAt: null,
        },
      );
      assert.deepEqual(
        updateFilters.find(filter => filter.version === undefined),
        {
        _id: otherMovementId,
        userId: ownerId,
        deletedAt: null,
        },
      );
    });
  } finally {
    Movement.find = originalFind;
    Movement.findOne = originalFindOne;
    Movement.findOneAndUpdate = originalUpdate;
    Movement.findOneAndDelete = originalDelete;
  }
});

test('idempotent movement creation is scoped and ignores a supplied owner', async () => {
  const originalFindOne = Movement.findOne;
  const originalCreate = Movement.create;
  const ownerId = '507f1f77bcf86cd799439011';
  const clientId = 'local-movement-0001';
  let storedDocument;
  let lookupFilter;
  Movement.findOne = async filter => {
    lookupFilter = filter;
    return storedDocument ?? null;
  };
  Movement.create = async document => {
    storedDocument = { ...document, _id: '507f1f77bcf86cd799439013' };
    return storedDocument;
  };

  const app = express();
  app.use(express.json(), requireAuth, movementRoutes);
  const headers = {
    Authorization: `Bearer ${createAccessToken(ownerId)}`,
    'Content-Type': 'application/json',
  };
  try {
    await withServer(app, async baseUrl => {
      const payload = {
        title: 'Arriendo',
        category: 'Vivienda',
        amount: 100000,
        income: false,
        date: '2026-01-15',
        clientId,
        clientUpdatedAt: '2026-01-15T12:00:00.000Z',
        userId: '507f1f77bcf86cd799439099',
      };
      const first = await fetch(baseUrl, {
        method: 'POST',
        headers,
        body: JSON.stringify(payload),
      });
      const second = await fetch(baseUrl, {
        method: 'POST',
        headers,
        body: JSON.stringify(payload),
      });

      assert.equal(first.status, 201);
      assert.equal(second.status, 200);
      assert.equal(storedDocument.userId, ownerId);
      assert.equal(storedDocument.clientId, clientId);
      assert.deepEqual(lookupFilter, { userId: ownerId, clientId });
    });
  } finally {
    Movement.findOne = originalFindOne;
    Movement.create = originalCreate;
  }
});

test('newer concurrent movement edit wins and archives the previous revision', async () => {
  const originalFindOne = Movement.findOne;
  const originalFindOneAndUpdate = Movement.findOneAndUpdate;
  const originalArchive = MovementConflict.updateOne;
  const ownerId = '507f1f77bcf86cd799439011';
  const movementId = '507f1f77bcf86cd799439013';
  let archived;
  let saved;
  const current = {
    id: movementId,
    _id: movementId,
    userId: ownerId,
    version: 2,
    clientUpdatedAt: new Date('2026-01-15T12:00:00.000Z'),
    deletedAt: null,
    title: 'Arriendo anterior',
    category: 'Vivienda',
    description: '',
    amount: 100000,
    income: false,
    date: '2026-01-15',
    toObject() {
      return { ...this };
    },
  };
  Movement.findOne = async () => current;
  MovementConflict.updateOne = async (filter, update) => {
    archived = { filter, snapshot: update.$setOnInsert };
  };
  Movement.findOneAndUpdate = async (filter, update) => {
    saved = { filter, update };
    return {
      ...current,
      ...update.$set,
      version: current.version + update.$inc.version,
      toObject() {
        return { ...this };
      },
    };
  };

  const app = express();
  app.use(express.json(), requireAuth, movementRoutes);
  try {
    await withServer(app, async baseUrl => {
      const response = await fetch(`${baseUrl}/${movementId}`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${createAccessToken(ownerId)}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          title: 'Arriendo actualizado',
          category: 'Vivienda',
          amount: 120000,
          income: false,
          date: '2026-01-15',
          baseVersion: 1,
          clientUpdatedAt: '2026-01-15T12:05:00.000Z',
        }),
      });
      const body = await response.json();

      assert.equal(response.status, 200);
      assert.equal(body._conflictResolved, 'local');
      assert.equal(body.version, 3);
      assert.equal(body.title, 'Arriendo actualizado');
      assert.deepEqual(archived.snapshot.payload, {
        title: 'Arriendo anterior',
        category: 'Vivienda',
        description: '',
        amount: 100000,
        income: false,
        date: '2026-01-15',
        accountId: null,
        cardId: null,
      });
      assert.equal(archived.snapshot.userId, ownerId);
      assert.equal(saved.filter.version, 2);
      assert.equal(saved.update.$inc.version, 1);
    });
  } finally {
    Movement.findOne = originalFindOne;
    Movement.findOneAndUpdate = originalFindOneAndUpdate;
    MovementConflict.updateOne = originalArchive;
  }
});

test('older concurrent edit is archived while the server revision stays active', async () => {
  const originalFindOne = Movement.findOne;
  const originalUpdate = Movement.findOneAndUpdate;
  const originalArchive = MovementConflict.updateOne;
  const ownerId = '507f1f77bcf86cd799439011';
  const movementId = '507f1f77bcf86cd799439014';
  let archived;
  let updateCalled = false;
  const current = {
    id: movementId,
    _id: movementId,
    userId: ownerId,
    version: 3,
    clientUpdatedAt: new Date('2026-01-15T12:00:00.000Z'),
    deletedAt: null,
    title: 'Pago actualizado',
    category: 'Hogar',
    description: '',
    amount: 125000,
    income: false,
    date: '2026-01-15',
    toObject() {
      return { ...this };
    },
  };
  Movement.findOne = async () => current;
  Movement.findOneAndUpdate = async () => {
    updateCalled = true;
    return null;
  };
  MovementConflict.updateOne = async (_filter, update) => {
    archived = update.$setOnInsert;
  };

  const app = express();
  app.use(express.json(), requireAuth, movementRoutes);
  try {
    await withServer(app, async baseUrl => {
      const response = await fetch(`${baseUrl}/${movementId}`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${createAccessToken(ownerId)}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          title: 'Edición antigua sin conexión',
          category: 'Hogar',
          amount: 90000,
          income: false,
          date: '2026-01-15',
          baseVersion: 1,
          clientUpdatedAt: '2026-01-15T11:00:00.000Z',
        }),
      });
      const body = await response.json();

      assert.equal(response.status, 200);
      assert.equal(body._conflictResolved, 'remote');
      assert.equal(body.title, 'Pago actualizado');
      assert.equal(updateCalled, false);
      assert.equal(archived.payload.title, 'Edición antigua sin conexión');
      assert.equal(archived.userId, ownerId);
    });
  } finally {
    Movement.findOne = originalFindOne;
    Movement.findOneAndUpdate = originalUpdate;
    MovementConflict.updateOne = originalArchive;
  }
});

test('finance modules validate inputs and scope reads by owner and type', async () => {
  const originalFind = FinanceItem.find;
  let query;
  FinanceItem.find = filter => {
    query = filter;
    return { sort: async () => [] };
  };

  const app = express();
  app.use(express.json(), requireAuth, financeRoutes);
  try {
    await withServer(app, async baseUrl => {
      const headers = {
        Authorization: `Bearer ${createAccessToken('507f1f77bcf86cd799439011')}`,
        'Content-Type': 'application/json',
      };
      const listed = await fetch(`${baseUrl}/budget`, { headers });
      const invalid = await fetch(`${baseUrl}/budget`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          data: {
            name: 'Presupuesto',
            amount: -1,
            period: 'monthly',
            startsOn: '2026-01-01',
          },
        }),
      });

      assert.equal(listed.status, 200);
      assert.deepEqual(query, {
        userId: '507f1f77bcf86cd799439011',
        type: 'budget',
        deletedAt: null,
      });
      assert.equal(invalid.status, 400);
    });
  } finally {
    FinanceItem.find = originalFind;
  }
});

test('goal metadata updates preserve savedAmount owned by the contribution ledger', async () => {
  const originalUpdate = FinanceItem.findOneAndUpdate;
  const goalId = '507f1f77bcf86cd799439012';
  let saved;
  FinanceItem.findOneAndUpdate = async (filter, update, options) => {
    saved = { filter, update, options };
    return { _id: goalId, data: { savedAmount: 75000 }, version: 3 };
  };

  const app = express();
  app.use(express.json(), requireAuth, financeRoutes);
  try {
    await withServer(app, async baseUrl => {
      const response = await fetch(`${baseUrl}/goal/${goalId}`, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${createAccessToken('507f1f77bcf86cd799439011')}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          data: {
            name: 'Viaje',
            targetAmount: 1000000,
            savedAmount: 0,
            targetDate: '2027-12-31',
          },
        }),
      });

      assert.equal(response.status, 200);
      assert.equal(saved.filter.userId, '507f1f77bcf86cd799439011');
      assert.equal(saved.filter.type, 'goal');
      assert.deepEqual(saved.update[0].$set.data.$mergeObjects[2], {
        savedAmount: '$data.savedAmount',
      });
      assert.deepEqual(saved.update[0].$set.version, { $add: ['$version', 1] });
      assert.deepEqual(saved.options, { new: true });
    });
  } finally {
    FinanceItem.findOneAndUpdate = originalUpdate;
  }
});

test('budgets accept legacy and weekly periods and validate custom calendar bounds', async () => {
  const originalCreate = FinanceItem.create;
  FinanceItem.create = async document => document;
  const app = express();
  app.use(express.json(), requireAuth, financeRoutes);
  try {
    await withServer(app, async baseUrl => {
      const headers = {
        Authorization: `Bearer ${createAccessToken('507f1f77bcf86cd799439011')}`,
        'Content-Type': 'application/json',
      };
      const input = { name: 'Presupuesto', amount: 1000, startsOn: '2024-02-29' };
      const postBudget = data => fetch(`${baseUrl}/budget`, {
        method: 'POST',
        headers,
        body: JSON.stringify({ data: { ...input, ...data } }),
      });
      for (const period of ['monthly', 'fortnightly', 'weekly']) {
        assert.equal((await postBudget({ period })).status, 201);
      }
      const fixedDay = await postBudget({ period: 'custom', endsOn: input.startsOn });
      assert.equal(fixedDay.status, 201);
      assert.equal((await fixedDay.json()).data.endsOn, input.startsOn);
      assert.equal((await postBudget({ period: 'custom' })).status, 400);
      assert.equal((await postBudget({ period: 'custom', endsOn: '2024-02-28' })).status, 400);
      assert.equal((await postBudget({ period: 'custom', endsOn: '2024-02-30' })).status, 400);
      assert.equal((await postBudget({ period: 'weekly', endsOn: '2024-02-29' })).status, 400);
    });
  } finally {
    FinanceItem.create = originalCreate;
  }
});

test('bank account and card metadata is validated without accepting full card numbers', async () => {
  const originalCreate = FinanceItem.create;
  const documents = [];
  FinanceItem.create = async document => {
    documents.push(document);
    return { _id: `finance-${documents.length}`, ...document };
  };

  const app = express();
  app.use(express.json(), requireAuth, financeRoutes);
  try {
    await withServer(app, async baseUrl => {
      const headers = {
        Authorization: `Bearer ${createAccessToken('507f1f77bcf86cd799439011')}`,
        'Content-Type': 'application/json',
      };
      const account = await fetch(`${baseUrl}/account`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          data: {
            name: 'Ahorros',
            alias: 'Gastos diarios',
            institution: 'bancolombia',
            kind: 'savings',
            initialBalance: 250000,
            last4: '1234',
            verifiedBalance: 240000,
            verifiedOn: '2026-02-01',
            archived: false,
          },
        }),
      });
      const invalidCardNumber = await fetch(`${baseUrl}/card`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          data: {
            name: 'Tarjeta no permitida',
            creditLimit: 100000,
            closingDay: 1,
            dueDay: 10,
            cardNumber: '4111111111111111',
          },
        }),
      });
      const invalidLast4 = await fetch(`${baseUrl}/account`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          data: {
            name: 'Ahorros',
            kind: 'savings',
            initialBalance: 0,
            last4: '12345',
          },
        }),
      });
      const invalidReconciliation = await fetch(`${baseUrl}/account`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          data: {
            name: 'Ahorros',
            kind: 'savings',
            initialBalance: 0,
            verifiedBalance: 1000,
          },
        }),
      });
      const card = await fetch(`${baseUrl}/card`, {
        method: 'POST',
        headers,
        body: JSON.stringify({
          data: {
            name: 'Tarjeta Nu',
            institution: 'nu',
            creditLimit: 1000000,
            closingDay: 15,
            dueDay: 25,
            last4: '5678',
            archived: true,
          },
        }),
      });

      assert.equal(account.status, 201);
      assert.equal(invalidCardNumber.status, 400);
      assert.equal(invalidLast4.status, 400);
      assert.equal(invalidReconciliation.status, 400);
      assert.equal(card.status, 201);
      assert.equal(documents.length, 2);
      assert.equal(
        documents.every(
          document => document.userId === '507f1f77bcf86cd799439011',
        ),
        true,
      );
      assert.equal(
        JSON.stringify(documents).includes('fullCardNumber'),
        false,
      );
    });
  } finally {
    FinanceItem.create = originalCreate;
  }
});
