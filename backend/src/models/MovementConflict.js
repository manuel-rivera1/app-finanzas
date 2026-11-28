import mongoose from 'mongoose';
import { isOpaqueId } from '../validation.js';

const schema = new mongoose.Schema(
  {
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
      index: true,
    },
    movementId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Movement',
      required: true,
      index: true,
    },
    clientUpdatedAt: { type: Date, required: true },
    conflictKey: { type: String, required: true },
    payload: {
      title: { type: String, required: true },
      category: { type: String, required: true },
      description: { type: String, default: '' },
      amount: { type: Number, required: true },
      income: { type: Boolean, required: true },
      date: { type: String, required: true },
      accountId: { type: String, default: null },
      cardId: { type: String, default: null },
      contactId: { type: String, validate: value => value == null || isOpaqueId(value) },
      reason: { type: String, trim: true, maxlength: 120 },
    },
  },
  { timestamps: true },
);

schema.index({ userId: 1, movementId: 1, clientUpdatedAt: -1 });
schema.index({ userId: 1, movementId: 1, conflictKey: 1 }, { unique: true });

export default mongoose.model('MovementConflict', schema);
