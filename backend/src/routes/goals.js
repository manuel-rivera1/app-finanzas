import { Router } from 'express';
import mongoose from 'mongoose';
import FinanceItem from '../models/FinanceItem.js';
import GoalEntry from '../models/GoalEntry.js';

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

router.param('goalId', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID de meta inválido' }),
);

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
      const filter = {
        _id: req.params.goalId,
        userId: ownerId,
        type: 'goal',
        deletedAt: null,
        ...(delta < 0
          ? { $expr: { $gte: ['$data.savedAmount', body.amount] } }
          : {}),
      };
      const goal = await FinanceItem.findOneAndUpdate(
        filter,
        { $inc: { 'data.savedAmount': delta, version: 1 } },
        { new: true, session },
      );
      if (!goal) {
        const exists = await FinanceItem.exists({
          _id: req.params.goalId,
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

      const [entry] = await GoalEntry.create(
        [
          {
            userId: ownerId,
            goalId: req.params.goalId,
            clientId: body.clientId,
            operation: body.operation,
            kind: body.kind,
            amount: body.amount,
            date: body.date,
            note: body.note?.trim() ?? '',
            linkedMovementId: body.linkedMovementId ?? null,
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

export default router;
