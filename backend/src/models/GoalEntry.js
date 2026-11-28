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
  },
  { timestamps: true },
);

schema.index({ userId: 1, clientId: 1 }, { unique: true });
schema.index({ userId: 1, goalId: 1, date: -1 });

export default mongoose.model('GoalEntry', schema);
