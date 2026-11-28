import { isDeepStrictEqual } from 'node:util';
import { Router } from 'express';
import ClassificationRecord from '../models/ClassificationRecord.js';
import { isOpaqueId } from '../validation.js';

const router = Router();

const objectWithKeys = (value, keys) =>
  value !== null &&
  typeof value === 'object' &&
  !Array.isArray(value) &&
  Object.keys(value).every(key => keys.includes(key));

const text = (value, max) => typeof value === 'string' && value.length <= max;

function contactData(value) {
  if (!objectWithKeys(value, ['name', 'alias', 'institution', 'category', 'note', 'archived'])) {
    return undefined;
  }
  const { name, alias = '', institution = 'other', category = '', note = '', archived = false } =
    value;
  if (
    !text(name, 100) ||
    !name.trim() ||
    !text(alias, 80) ||
    !['other', 'nequi', 'bancolombia', 'nu'].includes(institution) ||
    !text(category, 80) ||
    !text(note, 300) ||
    typeof archived !== 'boolean'
  ) {
    return undefined;
  }
  return {
    name: name.trim(),
    alias: alias.trim(),
    institution,
    category: category.trim(),
    note: note.trim(),
    archived,
  };
}

function ruleData(value) {
  if (!objectWithKeys(value, ['merchant', 'recipientId', 'reason', 'category', 'mode'])) {
    return undefined;
  }
  const { merchant = '', recipientId = '', reason = '', category, mode } = value;
  if (
    !text(merchant, 120) ||
    (recipientId !== '' && !isOpaqueId(recipientId)) ||
    !text(reason, 120) ||
    !text(category, 80) ||
    !category.trim() ||
    !['remember', 'alwaysAsk'].includes(mode)
  ) {
    return undefined;
  }
  const hasMerchant = merchant.trim().length > 0;
  const hasRecipientOrReason = recipientId !== '' || reason.trim().length > 0;
  if (hasMerchant === hasRecipientOrReason) return undefined;
  return { merchant: merchant.trim(), recipientId, reason: reason.trim(), category: category.trim(), mode };
}

const accessors = new Map([
  ['contacts', contactData],
  ['rules', ruleData],
]);

function publicRecord({ clientId, version, data }) {
  return { id: clientId, version, deleted: data === null, data };
}

router.use((req, res, next) => {
  res.set('Cache-Control', 'no-store');
  next();
});

router.param('kind', (req, res, next, kind) =>
  accessors.has(kind) ? next() : res.sendStatus(404),
);

router.get('/:kind', async (req, res) => {
  const records = await ClassificationRecord.find({
    userId: req.user.id,
    kind: req.params.kind,
  }).sort({ clientId: 1 }).lean();
  return res.json(records.map(publicRecord));
});

router.put('/:kind/:id', async (req, res) => {
  if (!isOpaqueId(req.params.id) || !objectWithKeys(req.body, ['baseVersion', 'mutationId', 'data'])) {
    return res.status(400).json({ error: 'Datos inválidos' });
  }
  const { baseVersion, mutationId, data } = req.body;
  const cleanData = data === null ? null : accessors.get(req.params.kind)(data);
  if (
    !Number.isSafeInteger(baseVersion) ||
    baseVersion < 0 ||
    baseVersion >= Number.MAX_SAFE_INTEGER ||
    !isOpaqueId(mutationId) ||
    cleanData === undefined
  ) {
    return res.status(400).json({ error: 'Datos o versión inválidos' });
  }

  const filter = { userId: req.user.id, kind: req.params.kind, clientId: req.params.id };
  const update = { lastMutationId: mutationId, version: baseVersion + 1, data: cleanData };
  if (baseVersion === 0) {
    try {
      const created = await ClassificationRecord.create({ ...filter, ...update });
      return res.status(201).json(publicRecord(created));
    } catch (error) {
      if (error.code !== 11000) throw error;
    }
  } else {
    const updated = await ClassificationRecord.findOneAndUpdate(
      { ...filter, version: baseVersion, lastMutationId: { $ne: mutationId } },
      { $set: update },
      { new: true, runValidators: true },
    );
    if (updated) return res.json(publicRecord(updated));
  }

  const current = await ClassificationRecord.findOne(filter).lean();
  if (
    current?.lastMutationId === mutationId &&
    current.version === update.version &&
    isDeepStrictEqual(current.data, cleanData)
  ) {
    return res.json(publicRecord(current));
  }
  return res.status(409).json({
    error: 'El registro cambió en otro dispositivo.',
    current: current ? publicRecord(current) : null,
  });
});

export default router;
