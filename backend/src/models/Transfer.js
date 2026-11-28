import mongoose from 'mongoose';

const schema = new mongoose.Schema(
  {
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
      index: true,
    },
    clientId: { type: String, trim: true, maxlength: 64 },
    version: { type: Number, required: true, default: 1, min: 1 },
    sourceAccountId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'FinanceItem',
      required: true,
    },
    destinationAccountId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'FinanceItem',
      required: true,
    },
    amount: {
      type: Number,
      required: true,
      min: 1,
      max: 1000000000000,
      validate: Number.isSafeInteger,
    },
    fee: {
      type: Number,
      required: true,
      min: 0,
      max: 1000000000000,
      validate: Number.isSafeInteger,
      default: 0,
    },
    description: { type: String, trim: true, maxlength: 500, default: '' },
    date: {
      type: String,
      required: true,
      validate: value => {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
        const parsed = new Date(`${value}T00:00:00Z`);
        return (
          !Number.isNaN(parsed.getTime()) &&
          parsed.toISOString().slice(0, 10) === value
        );
      },
    },
    deletedAt: { type: Date, default: null },
    reversedAt: { type: Date, default: null },
  },
  { timestamps: true },
);

schema.index(
  { userId: 1, clientId: 1 },
  { unique: true, partialFilterExpression: { clientId: { $type: 'string' } } },
);
schema.index({ userId: 1, date: -1 });

export default mongoose.model('Transfer', schema);
