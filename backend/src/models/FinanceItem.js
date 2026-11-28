import mongoose from 'mongoose';

const schema = new mongoose.Schema(
  {
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
      index: true,
    },
    type: {
      type: String,
      required: true,
      enum: [
        'category',
        'account',
        'card',
        'budget',
        'goal',
        'debt',
        'recurring',
        'settings',
      ],
    },
    clientId: { type: String, trim: true, maxlength: 64 },
    version: { type: Number, required: true, default: 1, min: 1 },
    deletedAt: { type: Date, default: null },
    lastMutationId: { type: String, maxlength: 64 },
    lastMutationHash: { type: String, maxlength: 64 },
    data: { type: mongoose.Schema.Types.Mixed, required: true },
  },
  { timestamps: true },
);

schema.index(
  { userId: 1, type: 1, clientId: 1 },
  { unique: true, partialFilterExpression: { clientId: { $type: 'string' } } },
);

export default mongoose.model('FinanceItem', schema);
