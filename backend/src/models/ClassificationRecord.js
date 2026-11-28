import mongoose from 'mongoose';
import { isOpaqueId } from '../validation.js';

const schema = new mongoose.Schema(
  {
    userId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    kind: { type: String, enum: ['contacts', 'rules'], required: true },
    clientId: { type: String, validate: isOpaqueId, required: true },
    lastMutationId: { type: String, validate: isOpaqueId, required: true },
    version: { type: Number, min: 1, validate: Number.isSafeInteger, required: true },
    data: { type: mongoose.Schema.Types.Mixed, default: null },
  },
  { timestamps: true },
);

schema.index({ userId: 1, kind: 1, clientId: 1 }, { unique: true });

export default mongoose.model('ClassificationRecord', schema);
