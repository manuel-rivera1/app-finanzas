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
    },
    accountId: {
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
  },
  { timestamps: true },
);

schema.index({ userId: 1, goalId: 1, accountId: 1 }, { unique: true });
schema.index({ userId: 1, accountId: 1 });

export default mongoose.model('GoalReservation', schema);
