import { createHash } from 'node:crypto';
import { Router } from 'express';
import mongoose from 'mongoose';
import Movement from '../models/Movement.js';
import MovementConflict from '../models/MovementConflict.js';
import FinanceItem from '../models/FinanceItem.js';
import { isOpaqueId } from '../validation.js';

const router = Router();
const csvClientId = /^csv_[A-Za-z0-9_-]{43}_[0-9]{1,4}$/;
const valid = body =>
  body &&
  typeof body.title === 'string' &&
  body.title.trim().length > 0 &&
  body.title.length <= 120 &&
  typeof body.category === 'string' &&
  body.category.trim().length > 0 &&
  body.category.length <= 80 &&
  (body.description === undefined ||
    (typeof body.description === 'string' && body.description.length <= 500)) &&
  (body.contactId == null || isOpaqueId(body.contactId)) &&
  (body.reason === undefined ||
    (typeof body.reason === 'string' && body.reason.length <= 120)) &&
  Number.isSafeInteger(body.amount) &&
  typeof body.income === 'boolean' &&
  typeof body.date === 'string' &&
  /^\d{4}-\d{2}-\d{2}$/.test(body.date) &&
  !Number.isNaN(Date.parse(`${body.date}T00:00:00Z`)) &&
  new Date(`${body.date}T00:00:00Z`).toISOString().slice(0, 10) === body.date;

const fields = ({
  title,
  category,
  description = '',
  amount,
  income,
  date,
  accountId = null,
  cardId = null,
  contactId,
  reason,
}) => ({
  title,
  category,
  description,
  amount,
  income,
  date,
  accountId,
  cardId,
  ...(contactId === undefined ? {} : { contactId }),
  ...(reason === undefined ? {} : { reason: reason.trim() }),
});

function conflictFields(movement) {
  const snapshot = fields(movement);
  for (const key of ['accountId', 'cardId']) {
    if (snapshot[key] != null) snapshot[key] = snapshot[key].toString();
  }
  return snapshot;
}

async function validateFinanceOwnership(body, userId) {
  for (const [field, type] of [
    ['accountId', 'account'],
    ['cardId', 'card'],
  ]) {
    if (body[field] === undefined || body[field] === null || body[field] === '') {
      continue;
    }
    if (
      typeof body[field] !== 'string' ||
      !mongoose.isObjectIdOrHexString(body[field]) ||
      !(await FinanceItem.exists({
        _id: body[field],
        userId,
        type,
        deletedAt: null,
      }))
    ) {
      return false;
    }
  }
  return true;
}

router.param('id', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID inválido' }),
);

function readClientUpdatedAt(value) {
  const parsed = typeof value === 'string' ? new Date(value) : new Date();
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function conflictKey(movementId, clientUpdatedAt, payload) {
  return createHash('sha256')
    .update(`${movementId}:${clientUpdatedAt.toISOString()}:${JSON.stringify(payload)}`)
    .digest('hex');
}

async function archiveConflict(userId, movementId, clientUpdatedAt, payload) {
  await MovementConflict.updateOne(
    {
      userId,
      movementId,
      conflictKey: conflictKey(movementId, clientUpdatedAt, payload),
    },
    {
      $setOnInsert: {
        userId,
        movementId,
        clientUpdatedAt,
        conflictKey: conflictKey(movementId, clientUpdatedAt, payload),
        payload,
      },
    },
    { upsert: true },
  );
}

function conflictResponse(movement, resolution) {
  return {
    ...movement.toObject(),
    _conflictResolved: resolution,
  };
}

function creationReplay(movement, isCsvImport) {
  return isCsvImport
    ? { ...movement.toObject(), _importAlreadyExists: true }
    : movement;
}

async function updateExisting(movement, body, userId, retries = 0) {
  const incomingAt = readClientUpdatedAt(body.clientUpdatedAt);
  if (!incomingAt) {
    return { status: 400, body: { error: 'Fecha de edición inválida' } };
  }
  if (
    retries === 0 &&
    body.baseVersion !== undefined &&
    (!Number.isSafeInteger(body.baseVersion) || body.baseVersion < 1)
  ) {
    return { status: 400, body: { error: 'Versión base inválida' } };
  }
  const incoming = fields({
    contactId: movement.contactId,
    reason: movement.reason,
    ...body,
  });

  if (movement.deletedAt) {
    await archiveConflict(userId, movement.id, incomingAt, incoming);
    return {
      status: 200,
      body: conflictResponse(movement, 'delete'),
    };
  }

  const baseVersion = Number.isSafeInteger(body.baseVersion)
    ? body.baseVersion
    : movement.version;
  const hasConflict = baseVersion !== movement.version;
  if (!hasConflict) {
    const monotonicClientAt = new Date(
      Math.max(incomingAt.getTime(), movement.clientUpdatedAt.getTime() + 1),
    );
    const updated = await Movement.findOneAndUpdate(
      {
        _id: movement.id,
        userId,
        version: movement.version,
        deletedAt: null,
      },
      {
        $set: { ...incoming, clientUpdatedAt: monotonicClientAt },
        $inc: { version: 1 },
      },
      { new: true, runValidators: true },
    );
    if (updated) return { status: 200, body: updated };
    const latest = await Movement.findOne({ _id: movement.id, userId });
    if (!latest) return { status: 404, body: { error: 'Movimiento no encontrado' } };
    if (retries >= 3) {
      await archiveConflict(userId, latest.id, incomingAt, incoming);
      return { status: 409, body: { error: 'Conflicto concurrente; reintenta' } };
    }
    return updateExisting(
      latest,
      { ...body, baseVersion: -1 },
      userId,
      retries + 1,
    );
  }

  const incomingWins = incomingAt.getTime() > movement.clientUpdatedAt.getTime();
  const archived = incomingWins
    ? conflictFields(movement)
    : incoming;
  const archivedAt = incomingWins ? movement.clientUpdatedAt : incomingAt;
  await archiveConflict(userId, movement.id, archivedAt, archived);
  if (!incomingWins) {
    return {
      status: 200,
      body: conflictResponse(movement, 'remote'),
    };
  }

  const updated = await Movement.findOneAndUpdate(
    { _id: movement.id, userId, version: movement.version, deletedAt: null },
    { $set: { ...incoming, clientUpdatedAt: incomingAt }, $inc: { version: 1 } },
    { new: true, runValidators: true },
  );
  if (updated) {
    return { status: 200, body: conflictResponse(updated, 'local') };
  }

  const latest = await Movement.findOne({ _id: movement.id, userId });
  if (!latest) return { status: 404, body: { error: 'Movimiento no encontrado' } };
  if (retries >= 3) {
    await archiveConflict(userId, latest.id, incomingAt, incoming);
    return { status: 409, body: { error: 'Conflicto concurrente; reintenta' } };
  }
  return updateExisting(
    latest,
    { ...body, baseVersion: -1 },
    userId,
    retries + 1,
  );
}

router.get('/', async (req, res) => {
  const query = { userId: req.user.id };
  if (req.query.sync !== 'true') query.deletedAt = null;
  return res.json(await Movement.find(query).sort({ date: -1, createdAt: -1 }));
});

router.post('/', async (req, res) => {
  const body = req.body;
  if (
    !valid(body) ||
    (body.clientId !== undefined &&
      (typeof body.clientId !== 'string' ||
        body.clientId.length < 1 ||
        body.clientId.length > 64))
  ) {
    return res.status(400).json({ error: 'Datos inválidos' });
  }

  const userId = req.user.id;
  if (!(await validateFinanceOwnership(body, userId))) {
    return res.status(400).json({ error: 'Cuenta o tarjeta inválida' });
  }
  const clientUpdatedAt = readClientUpdatedAt(body.clientUpdatedAt);
  if (!clientUpdatedAt) {
    return res.status(400).json({ error: 'Fecha de edición inválida' });
  }

  const document = {
    ...fields(body),
    userId,
    clientId: body.clientId,
    clientUpdatedAt,
  };
  const isCsvImport = csvClientId.test(document.clientId ?? '');
  if (document.clientId) {
    const existing = await Movement.findOne({ userId, clientId: document.clientId });
    if (existing) {
      if (!isCsvImport && clientUpdatedAt > existing.clientUpdatedAt && !existing.deletedAt) {
        const result = await updateExisting(
          existing,
          { ...body, baseVersion: existing.version },
          userId,
        );
        return res.status(result.status).json(result.body);
      }
      return res.json(creationReplay(existing, isCsvImport));
    }
  }

  try {
    return res.status(201).json(await Movement.create(document));
  } catch (error) {
    if (error.code === 11000 && document.clientId) {
      const existing = await Movement.findOne({ userId, clientId: document.clientId });
      if (existing) return res.json(creationReplay(existing, isCsvImport));
    }
    throw error;
  }
});

router.put('/:id', async (req, res) => {
  if (!valid(req.body)) {
    return res.status(400).json({ error: 'Datos inválidos' });
  }
  const movement = await Movement.findOne({
    _id: req.params.id,
    userId: req.user.id,
  });
  if (!movement) return res.sendStatus(404);
  if (!(await validateFinanceOwnership(req.body, req.user.id))) {
    return res.status(400).json({ error: 'Cuenta o tarjeta inválida' });
  }
  const result = await updateExisting(movement, req.body, req.user.id);
  return res.status(result.status).json(result.body);
});

router.get('/:id/conflicts', async (req, res) => {
  const movement = await Movement.findOne({
    _id: req.params.id,
    userId: req.user.id,
  }).select('_id');
  if (!movement) return res.sendStatus(404);
  const conflicts = await MovementConflict.find({
    movementId: movement.id,
    userId: req.user.id,
  })
    .sort({ clientUpdatedAt: -1 })
    .limit(50)
    .select('payload clientUpdatedAt createdAt');
  return res.json(conflicts);
});

router.delete('/:id', async (req, res) => {
  const movement = await Movement.findOneAndUpdate(
    { _id: req.params.id, userId: req.user.id, deletedAt: null },
    { $set: { deletedAt: new Date() }, $inc: { version: 1 } },
    { new: true },
  );
  if (movement) return res.sendStatus(204);
  const existing = await Movement.findOne({
    _id: req.params.id,
    userId: req.user.id,
  }).select('_id');
  return existing ? res.sendStatus(204) : res.sendStatus(404);
});

export default router;
