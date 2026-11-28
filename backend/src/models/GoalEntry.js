import mongoose from 'mongoose';

const schema = new mongoose.Schema(
  {
    userId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: true,
      index: true,
    },
    goalId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'FinanceItem',
      required: true,
      index: true,
    },
    clientId: { type: String, required: true, trim: true, maxlength: 64 },
    operation: {
      type: String,
      required: true,
      enum: ['contribution', 'withdrawal'],
    },
    kind: {
      type: String,
      required: true,
      enum: ['manual', 'recurring', 'extraordinary'],
    },
    amount: { type: Number, required: true, min: 1 },
    date: { type: String, required: true },
    note: { type: String, default: '', maxlength: 500 },
    linkedMovementId: { type: String, default: null, maxlength: 64 },
    version: { type: Number, required: true, default: 1, min: 1 },
    supersedes: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'GoalEntry',
      default: null,
    },
    supersededAt: { type: Date, default: null },
    supersededBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'GoalEntry',
      default: null,
    },
    reversalOf: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'GoalEntry',
      default: null,
    },
    reversedAt: { type: Date, default: null },
    reversedBy: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'GoalEntry',
      default: null,
    },
  },
  { timestamps: true },
);

schema.index({ userId: 1, clientId: 1 }, { unique: true });
schema.index({ userId: 1, goalId: 1, date: -1 });
schema.index(
  { userId: 1, supersedes: 1 },
  { unique: true, partialFilterExpression: { supersedes: { $type: 'objectId' } } },
);
schema.index(
  { userId: 1, reversalOf: 1 },
  { unique: true, partialFilterExpression: { reversalOf: { $type: 'objectId' } } },
);

export default mongoose.model('GoalEntry', schema);
