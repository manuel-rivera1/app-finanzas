import { Router } from 'express';
import { mutation, mutationFields, isReplay } from '../financeWriteProtocol.js';
import { validGoalMetadata, validGoalOpening } from '../goalMetadata.js';
import mongoose from 'mongoose';
import FinanceItem from '../models/FinanceItem.js';

const router = Router();
const types = new Set([
  'category',
  'account',
  'card',
  'budget',
  'goal',
  'debt',
  'recurring',
  'settings',
]);
const integer = value => Number.isSafeInteger(value);
function conflict(res, current, error = 'El registro cambió en otro dispositivo.') {
  return res.status(409).json({ error, current: current ?? null });
}
// Clients must check this before attempting versioned writes against an old deployment.
router.use((req, res, next) => {
  res.set('X-FinanControl-Finance-Protocol', '1');
  res.set('Cache-Control', 'no-store');
  next();
});

const nonEmpty = (value, max = 120) =>
  typeof value === 'string' && value.trim().length > 0 && value.length <= max;
const date = value =>
  typeof value === 'string' &&
  /^\d{4}-\d{2}-\d{2}$/.test(value) &&
  !Number.isNaN(Date.parse(`${value}T00:00:00Z`)) &&
  new Date(`${value}T00:00:00Z`).toISOString().slice(0, 10) === value;
const institutions = ['other', 'nequi', 'bancolombia', 'nu'];
const optionalAlias = data =>
  data.alias === undefined ||
  data.alias === '' ||
  nonEmpty(data.alias, 80);
const optionalInstitution = data =>
  data.institution === undefined || institutions.includes(data.institution);
const optionalLast4 = data =>
  data.last4 === undefined ||
  data.last4 === '' ||
  (typeof data.last4 === 'string' && /^\d{4}$/.test(data.last4));
const optionalArchived = data =>
  data.archived === undefined || typeof data.archived === 'boolean';
const onlyKeys = (data, allowed) =>
  Object.keys(data).every(key => allowed.includes(key));
function withoutGoalMilestones(data) {
  const copy = { ...data };
  delete copy.milestones;
  delete copy.milestoneVersion;
  return copy;
}

const validators = {
  category: data =>
    nonEmpty(data.name, 80) && ['income', 'expense', 'both'].includes(data.kind),
  account: data =>
    onlyKeys(data, [
      'name',
      'alias',
      'institution',
      'kind',
      'last4',
      'initialBalance',
      'verifiedBalance',
      'verifiedOn',
      'archived',
    ]) &&
    nonEmpty(data.name, 80) &&
    ['cash', 'checking', 'savings', 'debit', 'wallet', 'other'].includes(data.kind) &&
    integer(data.initialBalance) &&
    data.initialBalance >= 0 &&
    optionalAlias(data) &&
    optionalInstitution(data) &&
    optionalLast4(data) &&
    optionalArchived(data) &&
    (data.verifiedBalance === undefined ||
      (integer(data.verifiedBalance) && data.verifiedBalance >= 0)) &&
    (data.verifiedBalance === undefined
      ? data.verifiedOn === undefined || data.verifiedOn === ''
      : date(data.verifiedOn)),
  card: data =>
    onlyKeys(data, [
      'name',
      'alias',
      'institution',
      'last4',
      'creditLimit',
      'closingDay',
      'dueDay',
      'archived',
    ]) &&
    nonEmpty(data.name, 80) &&
    integer(data.creditLimit) &&
    data.creditLimit >= 0 &&
    Number.isInteger(data.closingDay) &&
    data.closingDay >= 1 &&
    data.closingDay <= 31 &&
    Number.isInteger(data.dueDay) &&
    data.dueDay >= 1 &&
    data.dueDay <= 31 &&
    optionalAlias(data) &&
    optionalInstitution(data) &&
    optionalLast4(data) &&
    optionalArchived(data),
  budget: data =>
    nonEmpty(data.name, 120) &&
    integer(data.amount) &&
    data.amount > 0 &&
    ['weekly', 'fortnightly', 'monthly', 'custom'].includes(data.period) &&
    date(data.startsOn) &&
    (data.period === 'custom'
      ? date(data.endsOn) && data.endsOn >= data.startsOn
      : data.endsOn === undefined || data.endsOn === '') &&
    (data.category === '' || data.category === undefined || nonEmpty(data.category, 80)),
  goal: data =>
    nonEmpty(data.name, 120) &&
    integer(data.targetAmount) &&
    data.targetAmount > 0 &&
    integer(data.savedAmount) &&
    data.savedAmount >= 0 &&
    (data.monthlyContribution === undefined ||
      (integer(data.monthlyContribution) && data.monthlyContribution >= 0)) &&
    (data.targetDate === '' || date(data.targetDate)) &&
    validGoalMetadata(data),
  debt: data =>
    nonEmpty(data.name, 120) &&
    integer(data.totalAmount) &&
    data.totalAmount > 0 &&
    integer(data.remainingAmount) &&
    data.remainingAmount >= 0 &&
    data.remainingAmount <= data.totalAmount &&
    (data.dueDate === '' || date(data.dueDate)),
  recurring: data =>
    nonEmpty(data.name, 120) &&
    integer(data.amount) &&
    data.amount > 0 &&
    nonEmpty(data.category, 80) &&
    ['weekly', 'fortnightly', 'monthly'].includes(data.frequency) &&
    date(data.nextDate) &&
    typeof data.enabled === 'boolean',
  settings: data =>
    ['system', 'dark', 'light'].includes(data.theme) &&
    (data.displayName === '' || nonEmpty(data.displayName, 80)),
};

router.param('type', (req, res, next, type) =>
  types.has(type) ? next() : res.status(404).json({ error: 'Módulo no encontrado' }),
);
router.param('id', (req, res, next, id) =>
  mongoose.isObjectIdOrHexString(id)
    ? next()
    : res.status(400).json({ error: 'ID inválido' }),
);

router.get('/:type', async (req, res) => {
  const filter = { userId: req.user.id, type: req.params.type };
  if (req.query.sync !== 'true') filter.deletedAt = null;
  return res.json(await FinanceItem.find(filter).sort({ updatedAt: -1 }));
});

router.post(['/:type', '/:type/versioned'], async (req, res) => {
  const { data, clientId } = req.body ?? {};
  if (req.path.endsWith('/versioned') && req.params.type === 'goal' && !validGoalOpening(data)) {
    return res.status(400).json({ error: 'Registra el ahorro mediante aportes' });
  }
  if (req.path.endsWith('/versioned') && !clientId) {
    return res.status(400).json({ error: 'Se requiere clientId' });
  }
  if (
    !data ||
    typeof data !== 'object' ||
    Array.isArray(data) ||
    !validators[req.params.type](data) ||
    (clientId !== undefined &&
      (typeof clientId !== 'string' || clientId.length < 1 || clientId.length > 64))
  ) {
    return res.status(400).json({ error: 'Datos inválidos' });
  }

  const filter = {
    userId: req.user.id,
    type: req.params.type,
    ...(clientId ? { clientId } : {}),
  };
  if (clientId) {
    const existing = await FinanceItem.findOne(filter);
    if (existing) return res.json(existing);
  }
  try {
    return res.status(201).json(
      await FinanceItem.create({
        ...filter,
        clientId,
        data: req.params.type === 'goal' ? withoutGoalMilestones(data) : data,
      }),
    );
  } catch (error) {
    if (error.code === 11000 && clientId) {
      const existing = await FinanceItem.findOne(filter);
      if (existing) return res.json(existing);
    }
    throw error;
  }
});

router.put(['/:type/:id', '/:type/:id/versioned'], async (req, res) => {
  const { data } = req.body ?? {};
  const write = mutation(req.body, 'update');
  if (write === false || (req.path.endsWith('/versioned') && !write)) {
    return res.status(400).json({ error: 'Versión o mutación inválida' });
  }
  if (
    !data ||
    typeof data !== 'object' ||
    Array.isArray(data) ||
    !validators[req.params.type](data)
  ) {
    return res.status(400).json({ error: 'Datos inválidos' });
  }
  const filter = {
    _id: req.params.id,
    userId: req.user.id,
    type: req.params.type,
    deletedAt: null,
    ...(write ? { version: write.baseVersion, lastMutationId: { $ne: write.mutationId } } : {}),
    ...(req.params.type === 'goal' ? {
      $expr: {
        $lte: [
          { $ifNull: [{ $max: '$data.milestones.amount' }, 0] },
          data.targetAmount,
        ],
      },
    } : {}),
  };
  const update =
    req.params.type === 'goal'
      ? [
          {
            $set: {
              data: {
                $mergeObjects: [
                  '$data',
                  { $literal: withoutGoalMilestones(data) },
                  { savedAmount: '$data.savedAmount' },
                ],
              },
              version: { $add: ['$version', 1] },
              ...mutationFields(write),
            },
          },
        ]
      : { $set: { data, ...mutationFields(write) }, $inc: { version: 1 } };
  const item = await FinanceItem.findOneAndUpdate(
    filter,
    update,
    Array.isArray(update)
      ? { new: true }
      : { new: true, runValidators: true },
  );
  if (item) return res.json(item);
  if (write) {
    const current = await FinanceItem.findOne({
      _id: req.params.id, userId: req.user.id, type: req.params.type,
    });
    if (!current) return res.sendStatus(404);
    if (isReplay(current, write) && !current.deletedAt) return res.json(current);
    return conflict(res, current);
  }
  if (filter.$expr) {
    const { $expr, ...ownerFilter } = filter;
    if (await FinanceItem.exists(ownerFilter)) {
      return res.status(409).json({
        error: 'Ajusta los hitos antes de reducir el objetivo de ahorro',
      });
    }
  }
  return res.sendStatus(404);
});

router.delete(['/:type/:id', '/:type/:id/versioned'], async (req, res) => {
  const write = mutation(req.body, 'delete');
  if (write === false || (req.path.endsWith('/versioned') && !write)) {
    return res.status(400).json({ error: 'Versión o mutación inválida' });
  }
  const item = await FinanceItem.findOneAndUpdate(
    {
      _id: req.params.id,
      userId: req.user.id,
      type: req.params.type,
      deletedAt: null,
      ...(write ? { version: write.baseVersion, lastMutationId: { $ne: write.mutationId } } : {}),
    },
    { $set: { deletedAt: new Date(), ...mutationFields(write) }, $inc: { version: 1 } },
    { new: true },
  );
  if (item) return res.sendStatus(204);
  if (write) {
    const current = await FinanceItem.findOne({
      _id: req.params.id, userId: req.user.id, type: req.params.type,
    });
    if (!current) return res.sendStatus(404);
    if (isReplay(current, write) && current.deletedAt) return res.sendStatus(204);
    return conflict(res, current);
  }
  const existing = await FinanceItem.findOne({
    _id: req.params.id,
    userId: req.user.id,
    type: req.params.type,
  }).select('_id');
  return existing ? res.sendStatus(204) : res.sendStatus(404);
});

export default router;
