import { Router } from 'express';
import mongoose from 'mongoose';
import FinanceItem from '../models/FinanceItem.js';
import GoalEntry from '../models/GoalEntry.js';
import GoalReservation from '../models/GoalReservation.js';
import Movement from '../models/Movement.js';
import Transfer from '../models/Transfer.js';

const router = Router();
const maxAmount = 1000000000000;

const validDate = value =>
  typeof value === 'string' &&
  /^\d{4}-\d{2}-\d{2}$/.test(value) &&
  !Number.isNaN(Date.parse(`${value}T00:00:00Z`)) &&
  new Date(`${value}T00:00:00Z`).toISOString().slice(0, 10) === value;

const valid = body =>
  body &&
  ['contribution', 'withdrawal'].includes(body.operation) &&
  ['manual', 'recurring', 'extraordinary'].includes(body.kind) &&
  Number.isSafeInteger(body.amount) &&
  body.amount > 0 &&
  body.amount <= maxAmount &&
  validDate(body.date) &&
  typeof body.clientId === 'string' &&
  body.clientId.length >= 1 &&
  body.clientId.length <= 64 &&
  (body.note === undefined ||
    (typeof body.note === 'string' && body.note.length <= 500)) &&
  (body.linkedMovementId === undefined ||
    (typeof body.linkedMovementId === 'string' &&
      body.linkedMovementId.length <= 64));

const deltaFor = entry =>
  entry.operation === 'withdrawal' ? -entry.amount : entry.amount;

async function applyGoalDelta({ goalId, ownerId, delta, session }) {
  const filter = {
    _id: goalId,
    userId: ownerId,
    type: 'goal',
    deletedAt: null,
    ...(delta < 0 ? { $expr: { $gte: ['$data.savedAmount', -delta] } } : {}),
  };
  const goal = await FinanceItem.findOneAndUpdate(
    filter,
    { $inc: { 'data.savedAmount': delta, version: 1 } },
    { new: true, session },
  );
  if (goal) return goal;

  const exists = await FinanceItem.exists({
    _id: goalId,
    userId: ownerId,
    type: 'goal',
    deletedAt: null,
  }).session(session);
  const error = new Error(
    exists ? 'El saldo de la meta es insuficiente' : 'Meta no encontrada',
  );
  error.status = exists ? 409 : 404;
  throw error;
}

function entryFields(body) {
  return {
    operation: body.operation,
    kind: body.kind,
    amount: body.amount,
    date: body.date,
    note: body.note?.trim() ?? '',
    linkedMovementId: body.linkedMovementId ?? null,
  };
}

router.param('goalId', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID de meta inválido' }),
);
router.param('entryId', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID de registro inválido' }),
);
router.param('accountId', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID de cuenta inválido' }),
);

router.put('/:goalId/milestones', async (req, res) => {
  const { version, milestones } = req.body ?? {};
  if (
    !Number.isSafeInteger(version) ||
    version < 0 ||
    version >= Number.MAX_SAFE_INTEGER ||
    !Array.isArray(milestones) ||
    milestones.length > 12 ||
    milestones.some(item =>
      !item ||
      typeof item.label !== 'string' ||
      !item.label.trim() ||
      item.label.length > 80 ||
      !Number.isSafeInteger(item.amount) ||
      item.amount <= 0,
    ) ||
    new Set(milestones.map(item => item.amount)).size !== milestones.length
  ) {
    return res.status(400).json({ error: 'Hitos de ahorro inválidos' });
  }
  const ordered = milestones
    .map(({ label, amount }) => ({ label: label.trim(), amount }))
    .sort((left, right) => left.amount - right.amount);
  const threshold = ordered.at(-1)?.amount ?? 0;
  const filter = {
    _id: req.params.goalId,
    userId: req.user.id,
    type: 'goal',
    deletedAt: null,
  };
  const changed = await FinanceItem.findOneAndUpdate(
    {
      ...filter,
      $expr: {
        $and: [
          { $eq: [{ $ifNull: ['$data.milestoneVersion', 0] }, version] },
          { $gte: ['$data.targetAmount', threshold] },
        ],
      },
    },
    { $set: { 'data.milestones': ordered, 'data.milestoneVersion': version + 1 } },
    { new: true },
  );
  if (changed) return res.json({ milestones: ordered, version: version + 1 });

  const current = await FinanceItem.findOne(filter);
  if (!current) return res.sendStatus(404);
  if (
    current.data.milestoneVersion === version + 1 &&
    current.data.milestones?.length === ordered.length &&
    ordered.every(({ label, amount }, index) =>
      current.data.milestones[index].label === label &&
      current.data.milestones[index].amount === amount,
    )
  ) {
    return res.json({ milestones: ordered, version: version + 1 });
  }
  if (threshold > current.data.targetAmount) {
    return res.status(400).json({ error: 'El hito supera el objetivo de ahorro' });
  }
  return res.status(409).json({ error: 'Los hitos cambiaron en otro dispositivo' });
});

router.get('/:goalId/reservations', async (req, res) => {
  const goal = await FinanceItem.exists({
    _id: req.params.goalId,
    userId: req.user.id,
    type: 'goal',
    deletedAt: null,
  });
  if (!goal) return res.sendStatus(404);
  return res.json(
    await GoalReservation.find({
      userId: req.user.id,
      goalId: req.params.goalId,
    }).sort({ createdAt: 1 }),
  );
});

router.put('/:goalId/reservations/:accountId', async (req, res) => {
  const amount = req.body?.amount;
  if (!Number.isSafeInteger(amount) || amount <= 0 || amount > maxAmount) {
    return res.status(400).json({ error: 'Valor de reserva inválido' });
  }

  const session = await mongoose.startSession();
  let reservation;
  try {
    await session.withTransaction(async () => {
      const account = await FinanceItem.findOneAndUpdate(
        {
          _id: req.params.accountId,
          userId: req.user.id,
          type: 'account',
          deletedAt: null,
          'data.archived': { $ne: true },
        },
        { $inc: { version: 1 } },
        { new: true, session },
      );
      if (!account) {
        const error = new Error('Cuenta no encontrada o archivada');
        error.status = 404;
        throw error;
      }
      const goal = await FinanceItem.findOneAndUpdate(
        {
          _id: req.params.goalId,
          userId: req.user.id,
          type: 'goal',
          deletedAt: null,
        },
        { $inc: { version: 1 } },
        { new: true, session },
      );
      if (!goal) {
        const error = new Error('Meta no encontrada');
        error.status = 404;
        throw error;
      }

      const existing = await GoalReservation.findOne({
        userId: req.user.id,
        goalId: goal._id,
        accountId: account._id,
      }).session(session);
      const [movements, transfers, accountReservations, goalReservations] =
        await Promise.all([
          Movement.find({
            userId: req.user.id,
            accountId: account._id,
            deletedAt: null,
          })
            .select('amount income')
            .session(session),
          Transfer.find({
            userId: req.user.id,
            deletedAt: null,
            reversedAt: null,
            $or: [
              { sourceAccountId: account._id },
              { destinationAccountId: account._id },
            ],
          })
            .select('sourceAccountId destinationAccountId amount fee')
            .session(session),
          GoalReservation.find({
            userId: req.user.id,
            accountId: account._id,
            goalId: { $ne: goal._id },
          })
            .select('amount')
            .session(session),
          GoalReservation.find({
            userId: req.user.id,
            goalId: goal._id,
            accountId: { $ne: account._id },
          })
            .select('amount')
            .session(session),
        ]);
      let calculatedBalance = account.data.initialBalance ?? 0;
      for (const movement of movements) {
        calculatedBalance += movement.income ? movement.amount : -movement.amount;
      }
      for (const transfer of transfers) {
        if (String(transfer.sourceAccountId) === String(account._id)) {
          calculatedBalance -= transfer.amount + transfer.fee;
        } else {
          calculatedBalance += transfer.amount;
        }
      }
      const alreadyReservedOnAccount = accountReservations.reduce(
        (total, item) => total + item.amount,
        0,
      );
      const availableBalance = calculatedBalance - alreadyReservedOnAccount;
      const alreadyReservedForGoal = goalReservations.reduce(
        (total, item) => total + item.amount,
        0,
      );
      const remainingTarget = Math.max(
        0,
        (goal.data.targetAmount ?? 0) - (goal.data.savedAmount ?? 0),
      );
      if (amount > availableBalance || amount + alreadyReservedForGoal > remainingTarget) {
        const error = new Error(
          amount > availableBalance
            ? 'El saldo disponible de la cuenta no alcanza después de otras reservas'
            : 'La reserva supera el valor pendiente de la meta',
        );
        error.status = 409;
        throw error;
      }
      reservation = await GoalReservation.findOneAndUpdate(
        {
          userId: req.user.id,
          goalId: goal._id,
          accountId: account._id,
        },
        { $set: { amount } },
        { new: true, upsert: true, runValidators: true, session },
      );
    });
  } catch (error) {
    if (error.status === 404 || error.status === 409) {
      return res.status(error.status).json({ error: error.message });
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return res.json(reservation);
});

router.delete('/:goalId/reservations/:accountId', async (req, res) => {
  const goal = await FinanceItem.exists({
    _id: req.params.goalId,
    userId: req.user.id,
    type: 'goal',
    deletedAt: null,
  });
  if (!goal) return res.sendStatus(404);
  await GoalReservation.deleteOne({
    userId: req.user.id,
    goalId: req.params.goalId,
    accountId: req.params.accountId,
  });
  return res.sendStatus(204);
});

router.get('/:goalId/entries', async (req, res) => {
  const goal = await FinanceItem.findOne({
    _id: req.params.goalId,
    userId: req.user.id,
    type: 'goal',
    deletedAt: null,
  }).select('_id');
  if (!goal) return res.sendStatus(404);
  return res.json(
    await GoalEntry.find({
      userId: req.user.id,
      goalId: req.params.goalId,
    }).sort({ date: -1, createdAt: -1 }),
  );
});

router.post('/:goalId/entries', async (req, res) => {
  const body = req.body;
  if (!valid(body)) {
    return res.status(400).json({ error: 'Datos del aporte o retiro inválidos' });
  }

  const ownerId = req.user.id;
  const existing = await GoalEntry.findOne({
    userId: ownerId,
    clientId: body.clientId,
  });
  if (existing) {
    if (String(existing.goalId) !== req.params.goalId) {
      return res.status(409).json({ error: 'El identificador ya fue utilizado' });
    }
    return res.json({ entry: existing, savedAmount: undefined });
  }

  const delta = body.operation === 'withdrawal' ? -body.amount : body.amount;
  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      const goal = await applyGoalDelta({
        goalId: req.params.goalId,
        ownerId,
        delta,
        session,
      });

      const [entry] = await GoalEntry.create(
        [
          {
            userId: ownerId,
            goalId: req.params.goalId,
            clientId: body.clientId,
            ...entryFields(body),
          },
        ],
        { session },
      );
      result = { entry, savedAmount: goal.data.savedAmount };
    });
  } catch (error) {
    if (error.code === 11000) {
      const duplicate = await GoalEntry.findOne({
        userId: ownerId,
        clientId: body.clientId,
      });
      if (duplicate && String(duplicate.goalId) === req.params.goalId) {
        return res.json({ entry: duplicate, savedAmount: undefined });
      }
      if (duplicate) {
        return res.status(409).json({ error: 'El identificador ya fue utilizado' });
      }
    }
    if (error.status === 404 || error.status === 409) {
      return res.status(error.status).json({ error: error.message });
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return res.status(201).json(result);
});

router.put('/:goalId/entries/:entryId', async (req, res) => {
  const body = req.body;
  if (
    !valid(body) ||
    !Number.isSafeInteger(body.baseVersion) ||
    body.baseVersion < 1
  ) {
    return res.status(400).json({ error: 'Datos o versión inválidos' });
  }
  const ownerId = req.user.id;
  const existingRequest = await GoalEntry.findOne({
    userId: ownerId,
    clientId: body.clientId,
  });
  if (existingRequest) {
    if (
      String(existingRequest.goalId) !== req.params.goalId ||
      String(existingRequest.supersedes) !== req.params.entryId
    ) {
      return res.status(409).json({ error: 'El identificador ya fue utilizado' });
    }
    return res.json({ entry: existingRequest, savedAmount: undefined });
  }

  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      const original = await GoalEntry.findOne({
        _id: req.params.entryId,
        userId: ownerId,
        goalId: req.params.goalId,
      }).session(session);
      if (!original) {
        const error = new Error('Aporte o retiro no encontrado');
        error.status = 404;
        throw error;
      }
      if (
        original.version !== body.baseVersion ||
        original.supersededAt ||
        original.reversedAt ||
        original.reversalOf
      ) {
        const error = new Error('El registro cambió o ya no se puede editar');
        error.status = 409;
        throw error;
      }

      const replacementFields = entryFields(body);
      const adjustment = deltaFor(replacementFields) - deltaFor(original);
      const goal = await applyGoalDelta({
        goalId: req.params.goalId,
        ownerId,
        delta: adjustment,
        session,
      });
      const [replacement] = await GoalEntry.create(
        [
          {
            userId: ownerId,
            goalId: req.params.goalId,
            clientId: body.clientId,
            ...replacementFields,
            supersedes: original._id,
          },
        ],
        { session },
      );
      const updatedOriginal = await GoalEntry.findOneAndUpdate(
        {
          _id: original._id,
          userId: ownerId,
          version: body.baseVersion,
          supersededAt: null,
          reversedAt: null,
        },
        {
          $set: { supersededAt: new Date(), supersededBy: replacement._id },
          $inc: { version: 1 },
        },
        { new: true, session },
      );
      if (!updatedOriginal) {
        const error = new Error('El registro cambió durante la edición');
        error.status = 409;
        throw error;
      }
      result = { entry: replacement, savedAmount: goal.data.savedAmount };
    });
  } catch (error) {
    if (error.code === 11000) {
      const duplicate = await GoalEntry.findOne({
        userId: ownerId,
        clientId: body.clientId,
      });
      if (duplicate && String(duplicate.supersedes) === req.params.entryId) {
        return res.json({ entry: duplicate, savedAmount: undefined });
      }
      if (duplicate) {
        return res.status(409).json({ error: 'El identificador ya fue utilizado' });
      }
    }
    if (error.status === 404 || error.status === 409) {
      return res.status(error.status).json({ error: error.message });
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return res.json(result);
});

router.post('/:goalId/entries/:entryId/reverse', async (req, res) => {
  const body = req.body;
  if (
    !body ||
    typeof body.clientId !== 'string' ||
    body.clientId.length < 1 ||
    body.clientId.length > 64 ||
    !Number.isSafeInteger(body.baseVersion) ||
    body.baseVersion < 1 ||
    !validDate(body.date) ||
    (body.note !== undefined &&
      (typeof body.note !== 'string' || body.note.length > 500))
  ) {
    return res.status(400).json({ error: 'Datos de reversión inválidos' });
  }

  const ownerId = req.user.id;
  const byClientId = await GoalEntry.findOne({
    userId: ownerId,
    clientId: body.clientId,
  });
  if (byClientId) {
    if (
      String(byClientId.goalId) !== req.params.goalId ||
      String(byClientId.reversalOf) !== req.params.entryId
    ) {
      return res.status(409).json({ error: 'El identificador ya fue utilizado' });
    }
    return res.json({ entry: byClientId, savedAmount: undefined });
  }
  const alreadyReversed = await GoalEntry.findOne({
    userId: ownerId,
    goalId: req.params.goalId,
    reversalOf: req.params.entryId,
  });
  if (alreadyReversed) {
    return res.json({ entry: alreadyReversed, savedAmount: undefined });
  }

  const session = await mongoose.startSession();
  let result;
  try {
    await session.withTransaction(async () => {
      const original = await GoalEntry.findOne({
        _id: req.params.entryId,
        userId: ownerId,
        goalId: req.params.goalId,
      }).session(session);
      if (!original) {
        const error = new Error('Aporte o retiro no encontrado');
        error.status = 404;
        throw error;
      }
      if (
        original.version !== body.baseVersion ||
        original.supersededAt ||
        original.reversedAt ||
        original.reversalOf
      ) {
        const error = new Error('El registro cambió o ya no se puede revertir');
        error.status = 409;
        throw error;
      }

      const goal = await applyGoalDelta({
        goalId: req.params.goalId,
        ownerId,
        delta: -deltaFor(original),
        session,
      });
      const [reversal] = await GoalEntry.create(
        [
          {
            userId: ownerId,
            goalId: req.params.goalId,
            clientId: body.clientId,
            operation:
              original.operation === 'contribution'
                ? 'withdrawal'
                : 'contribution',
            kind: original.kind,
            amount: original.amount,
            date: body.date,
            note: body.note?.trim() ?? `Reversión de ${original._id}`,
            reversalOf: original._id,
          },
        ],
        { session },
      );
      const updatedOriginal = await GoalEntry.findOneAndUpdate(
        {
          _id: original._id,
          userId: ownerId,
          version: body.baseVersion,
          reversedAt: null,
          supersededAt: null,
        },
        { $set: { reversedAt: new Date(), reversedBy: reversal._id }, $inc: { version: 1 } },
        { new: true, session },
      );
      if (!updatedOriginal) {
        const error = new Error('El registro cambió durante la reversión');
        error.status = 409;
        throw error;
      }
      result = { entry: reversal, savedAmount: goal.data.savedAmount };
    });
  } catch (error) {
    if (error.code === 11000) {
      const duplicate = await GoalEntry.findOne({
        userId: ownerId,
        goalId: req.params.goalId,
        reversalOf: req.params.entryId,
      });
      if (duplicate) {
        return res.json({ entry: duplicate, savedAmount: undefined });
      }
    }
    if (error.status === 404 || error.status === 409) {
      return res.status(error.status).json({ error: error.message });
    }
    throw error;
  } finally {
    await session.endSession();
  }
  return res.status(201).json(result);
});

export default router;
