import { Router } from 'express';
import mongoose from 'mongoose';
import FinanceItem from '../models/FinanceItem.js';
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
  mongoose.isObjectIdOrHexString(body.sourceAccountId) &&
  mongoose.isObjectIdOrHexString(body.destinationAccountId) &&
  body.sourceAccountId.toLowerCase() !== body.destinationAccountId.toLowerCase() &&
  Number.isSafeInteger(body.amount) &&
  body.amount > 0 &&
  body.amount <= maxAmount &&
  (body.fee === undefined ||
    (Number.isSafeInteger(body.fee) && body.fee >= 0 && body.fee <= maxAmount)) &&
  Number.isSafeInteger(body.amount + (body.fee ?? 0)) &&
  (body.description === undefined ||
    (typeof body.description === 'string' && body.description.length <= 500)) &&
  validDate(body.date) &&
  (body.clientId === undefined ||
    (typeof body.clientId === 'string' &&
      body.clientId.length >= 1 &&
      body.clientId.length <= 64));

router.param('id', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID inválido' }),
);

async function validateAccounts(body, userId) {
  const [source, destination] = await Promise.all([
    FinanceItem.findOne({
      _id: body.sourceAccountId,
      userId,
      type: 'account',
      deletedAt: null,
    }),
    FinanceItem.findOne({
      _id: body.destinationAccountId,
      userId,
      type: 'account',
      deletedAt: null,
    }),
  ]);
  return (
    source &&
    destination &&
    source.data?.archived !== true &&
    destination.data?.archived !== true
  );
}

function transferFields(body) {
  return {
    sourceAccountId: body.sourceAccountId,
    destinationAccountId: body.destinationAccountId,
    amount: body.amount,
    fee: body.fee ?? 0,
    description: body.description?.trim() ?? '',
    date: body.date,
  };
}

router.get('/', async (req, res) => {
  const filter = { userId: req.user.id };
  if (req.query.sync !== 'true') {
    filter.deletedAt = null;
    filter.reversedAt = null;
  }
  return res.json(await Transfer.find(filter).sort({ date: -1, createdAt: -1 }));
});

router.post('/', async (req, res) => {
  const body = req.body;
  if (!valid(body)) return res.status(400).json({ error: 'Datos inválidos' });
  const filter = body.clientId
    ? { userId: req.user.id, clientId: body.clientId }
    : null;
  if (filter) {
    const existing = await Transfer.findOne(filter);
    if (existing) return res.json(existing);
  }
  if (!(await validateAccounts(body, req.user.id))) {
    return res.status(400).json({ error: 'Las cuentas deben estar activas y pertenecer al usuario' });
  }

  try {
    return res.status(201).json(
      await Transfer.create({
        ...transferFields(body),
        userId: req.user.id,
        clientId: body.clientId,
      }),
    );
  } catch (error) {
    if (error.code === 11000 && filter) {
      const existing = await Transfer.findOne(filter);
      if (existing) return res.json(existing);
    }
    throw error;
  }
});

router.put('/:id', async (req, res) => {
  const body = req.body;
  if (
    !valid({ ...body, clientId: undefined }) ||
    !Number.isSafeInteger(body.baseVersion) ||
    body.baseVersion < 1
  ) {
    return res.status(400).json({ error: 'Datos o versión inválidos' });
  }
  if (!(await validateAccounts(body, req.user.id))) {
    return res.status(400).json({ error: 'Las cuentas deben estar activas y pertenecer al usuario' });
  }

  const filter = {
    _id: req.params.id,
    userId: req.user.id,
    version: body.baseVersion,
    deletedAt: null,
    reversedAt: null,
  };
  const updated = await Transfer.findOneAndUpdate(
    filter,
    { $set: transferFields(body), $inc: { version: 1 } },
    { new: true, runValidators: true },
  );
  if (updated) return res.json(updated);

  const current = await Transfer.findOne({ _id: req.params.id, userId: req.user.id });
  if (!current) return res.sendStatus(404);
  return res.status(409).json({
    error: 'La transferencia cambió en otro dispositivo; actualiza antes de editar.',
    current,
  });
});

router.post('/:id/reverse', async (req, res) => {
  const reversed = await Transfer.findOneAndUpdate(
    {
      _id: req.params.id,
      userId: req.user.id,
      deletedAt: null,
      reversedAt: null,
    },
    { $set: { reversedAt: new Date() }, $inc: { version: 1 } },
    { new: true },
  );
  if (reversed) return res.json(reversed);

  const existing = await Transfer.findOne({ _id: req.params.id, userId: req.user.id });
  if (!existing) return res.sendStatus(404);
  if (existing.reversedAt) return res.json(existing);
  return res.status(409).json({ error: 'No se puede revertir esta transferencia.' });
});

router.delete('/:id', async (req, res) => {
  const deleted = await Transfer.findOneAndUpdate(
    {
      _id: req.params.id,
      userId: req.user.id,
      deletedAt: null,
      reversedAt: null,
    },
    { $set: { deletedAt: new Date() }, $inc: { version: 1 } },
    { new: true },
  );
  if (deleted) return res.sendStatus(204);

  const existing = await Transfer.findOne({ _id: req.params.id, userId: req.user.id });
  if (!existing) return res.sendStatus(404);
  return existing.deletedAt ? res.sendStatus(204) : res.status(409).json({ error: 'Revierte la transferencia antes de eliminarla.' });
});

export default router;
