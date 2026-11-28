import assert from 'node:assert/strict';
import test from 'node:test';
import express from 'express';
import mongoose from 'mongoose';
import { MongoMemoryReplSet } from 'mongodb-memory-server';
import FinanceItem from '../src/models/FinanceItem.js';
import GoalEntry from '../src/models/GoalEntry.js';
import GoalReservation from '../src/models/GoalReservation.js';
import Movement from '../src/models/Movement.js';
import Transfer from '../src/models/Transfer.js';
import { createAccessToken, requireAuth } from '../src/middleware/auth.js';
import goalRoutes from '../src/routes/goals.js';
import financeRoutes from '../src/routes/finance.js';

process.env.JWT_ACCESS_SECRET = 'test-secret-with-at-least-thirty-two-characters';

const ownerId = new mongoose.Types.ObjectId();
const otherUserId = new mongoose.Types.ObjectId();

test(
  'Mongo replica-set transactions keep goal balances and audit entries consistent',
  { timeout: 180000 },
  async () => {
    const replicaSet = await MongoMemoryReplSet.create({
      replSet: { count: 1, storageEngine: 'wiredTiger' },
    });
    const app = express();
    app.use(express.json(), requireAuth, goalRoutes);
    app.use('/records', financeRoutes);
    const server = await new Promise(resolve => {
      const listener = app.listen(0, '127.0.0.1', () => resolve(listener));
    });

    try {
      await mongoose.connect(replicaSet.getUri('financontrol_goal_test'));
      await Promise.all([
        FinanceItem.init(),
        GoalEntry.init(),
        GoalReservation.init(),
        Movement.init(),
        Transfer.init(),
      ]);
      const goal = await FinanceItem.create({
        userId: ownerId,
        type: 'goal',
        data: {
          name: 'Meta de prueba aislada',
          targetAmount: 200000,
          savedAmount: 100000,
          targetDate: '2027-12-31',
        },
      });
      const baseUrl = `http://127.0.0.1:${server.address().port}`;
      const ownerHeaders = {
        Authorization: `Bearer ${createAccessToken(ownerId.toString())}`,
        'Content-Type': 'application/json',
      };
      const otherHeaders = {
        Authorization: `Bearer ${createAccessToken(otherUserId.toString())}`,
        'Content-Type': 'application/json',
      };
      const postEntryFor = (goalId, body, headers = ownerHeaders) =>
        fetch(`${baseUrl}/${goalId}/entries`, {
          method: 'POST',
          headers,
          body: JSON.stringify(body),
        });
      const postEntry = (body, headers = ownerHeaders) =>
        postEntryFor(goal.id, body, headers);

      const writeMilestones = (body, headers = ownerHeaders) =>
        fetch(`${baseUrl}/${goal.id}/milestones`, {
          method: 'PUT',
          headers,
          body: JSON.stringify(body),
        });
      const milestones = {
        version: 0,
        milestones: [{ label: 'Primer hito', amount: 150000 }],
      };
      assert.equal((await writeMilestones(milestones, otherHeaders)).status, 404);
      assert.equal((await writeMilestones({
        ...milestones,
        milestones: [{ label: 'Fuera de rango', amount: 250000 }],
      })).status, 400);
      const milestoneResponse = await writeMilestones(milestones);
      assert.equal(milestoneResponse.status, 200);
      assert.deepEqual(await milestoneResponse.json(), { ...milestones, version: 1 });
      assert.equal((await writeMilestones(milestones)).status, 200);
      assert.equal((await writeMilestones({ ...milestones, milestones: [] })).status, 409);

      const editGoal = data => fetch(`${baseUrl}/records/goal/${goal.id}`, {
        method: 'PUT',
        headers: ownerHeaders,
        body: JSON.stringify({ data }),
      });
      const editBody = { ...goal.data, savedAmount: 10, milestones: [], milestoneVersion: 2 };
      assert.equal((await editGoal({ ...editBody, targetAmount: 50000 })).status, 409);
      const genericGoalEdit = await editGoal(editBody);
      assert.equal(genericGoalEdit.status, 200);
      assert.equal((await genericGoalEdit.json()).data.milestoneVersion, 1);
      const unchanged = (await FinanceItem.findById(goal.id)).data;
      assert.equal(unchanged.savedAmount, 100000);
      assert.deepEqual(unchanged.milestones, milestones.milestones);
      assert.equal(await GoalEntry.countDocuments({ goalId: goal.id }), 0);
      assert.equal(await GoalReservation.countDocuments({ goalId: goal.id }), 0);

      const contribution = {
        clientId: 'integration-contribution-1',
        operation: 'contribution',
        kind: 'manual',
        amount: 20000,
        date: '2026-11-28',
        note: 'Prueba en replica set efímero',
      };
      const created = await postEntry(contribution);
      assert.equal(created.status, 201);
      assert.equal((await created.json()).savedAmount, 120000);

      const duplicate = await postEntry(contribution);
      assert.equal(duplicate.status, 200);
      assert.equal((await FinanceItem.findById(goal.id)).data.savedAmount, 120000);
      assert.equal(await GoalEntry.countDocuments({ goalId: goal.id }), 1);

      const insufficient = await postEntry({
        ...contribution,
        clientId: 'integration-withdrawal-too-large',
        operation: 'withdrawal',
        amount: 200000,
      });
      assert.equal(insufficient.status, 409);
      assert.equal((await FinanceItem.findById(goal.id)).data.savedAmount, 120000);
      assert.equal(await GoalEntry.countDocuments({ goalId: goal.id }), 1);

      const originalEntry = await GoalEntry.findOne({
        goalId: goal.id,
        clientId: contribution.clientId,
      });
      const editResponse = await fetch(
        `${baseUrl}/${goal.id}/entries/${originalEntry.id}`,
        {
          method: 'PUT',
          headers: ownerHeaders,
          body: JSON.stringify({
            ...contribution,
            clientId: 'integration-contribution-edit-1',
            amount: 30000,
            baseVersion: 1,
          }),
        },
      );
      assert.equal(editResponse.status, 200);
      assert.equal((await editResponse.json()).savedAmount, 130000);
      const replacement = await GoalEntry.findOne({
        goalId: goal.id,
        clientId: 'integration-contribution-edit-1',
      });
      assert.equal(String(replacement.supersedes), originalEntry.id);
      assert.ok((await GoalEntry.findById(originalEntry.id)).supersededAt);

      const reversalResponse = await fetch(
        `${baseUrl}/${goal.id}/entries/${replacement.id}/reverse`,
        {
          method: 'POST',
          headers: ownerHeaders,
          body: JSON.stringify({
            clientId: 'integration-contribution-reversal-1',
            baseVersion: 1,
            date: '2026-11-28',
          }),
        },
      );
      assert.equal(reversalResponse.status, 201);
      assert.equal((await reversalResponse.json()).savedAmount, 100000);
      assert.equal((await FinanceItem.findById(goal.id)).data.savedAmount, 100000);
      const reversal = await GoalEntry.findOne({
        reversalOf: replacement.id,
      });
      assert.equal(reversal.operation, 'withdrawal');
      assert.ok((await GoalEntry.findById(replacement.id)).reversedAt);

      const isolatedRead = await fetch(
        `${baseUrl}/${goal.id}/entries`,
        { headers: otherHeaders },
      );
      assert.equal(isolatedRead.status, 404);
      const isolatedWrite = await postEntry(
        { ...contribution, clientId: 'other-owner-attempt' },
        otherHeaders,
      );
      assert.equal(isolatedWrite.status, 404);
      assert.equal((await FinanceItem.findById(goal.id)).data.savedAmount, 100000);

      const concurrentGoal = await FinanceItem.create({
        userId: ownerId,
        type: 'goal',
        data: {
          name: 'Meta concurrente aislada',
          targetAmount: 100000,
          savedAmount: 100000,
          targetDate: '2027-12-31',
        },
      });
      const concurrentWithdrawals = await Promise.all([
        postEntryFor(concurrentGoal.id, {
          ...contribution,
          clientId: 'concurrent-withdrawal-a',
          operation: 'withdrawal',
          amount: 60000,
        }).then(response => response.status),
        postEntryFor(concurrentGoal.id, {
          ...contribution,
          clientId: 'concurrent-withdrawal-b',
          operation: 'withdrawal',
          amount: 60000,
        }).then(response => response.status),
      ]);
      assert.deepEqual(concurrentWithdrawals.sort(), [201, 409]);
      assert.ok((await FinanceItem.findById(concurrentGoal.id)).data.savedAmount >= 0);

      const reserveAccount = await FinanceItem.create({
        userId: ownerId,
        type: 'account',
        data: { name: 'Cuenta reservable', kind: 'savings', initialBalance: 100000 },
      });
      const reserveGoal = await FinanceItem.create({
        userId: ownerId,
        type: 'goal',
        data: { name: 'Reserva', targetAmount: 50000, savedAmount: 0 },
      });
      const secondReserveGoal = await FinanceItem.create({
        userId: ownerId,
        type: 'goal',
        data: { name: 'Otra reserva', targetAmount: 50000, savedAmount: 0 },
      });
      const secondReserveAccount = await FinanceItem.create({
        userId: ownerId,
        type: 'account',
        data: { name: 'Segunda cuenta', kind: 'savings', initialBalance: 100000 },
      });
      await Movement.create({
        userId: ownerId,
        accountId: reserveAccount.id,
        title: 'Gasto registrado',
        category: 'Hogar',
        amount: 40000,
        income: false,
        date: '2026-11-28',
      });
      await Transfer.create({
        userId: ownerId,
        sourceAccountId: reserveAccount.id,
        destinationAccountId: new mongoose.Types.ObjectId(),
        amount: 20000,
        fee: 1000,
        date: '2026-11-28',
      });
      const reserveUrl = `${baseUrl}/${reserveGoal.id}/reservations/${reserveAccount.id}`;
      const reserve = amount =>
        fetch(reserveUrl, {
          method: 'PUT',
          headers: ownerHeaders,
          body: JSON.stringify({ amount }),
        });
      const createdReservation = await reserve(30000);
      assert.equal(createdReservation.status, 200);
      assert.equal((await createdReservation.json()).amount, 30000);
      assert.equal((await reserve(30000)).status, 200);
      assert.equal(
        await GoalReservation.countDocuments({
          goalId: reserveGoal.id,
          accountId: reserveAccount.id,
        }),
        1,
      );
      const updatedReservation = await reserve(35000);
      assert.equal(updatedReservation.status, 200);
      assert.equal((await updatedReservation.json()).amount, 35000);
      assert.equal((await reserve(40000)).status, 409);

      const overReservedGoal = await fetch(
        `${baseUrl}/${reserveGoal.id}/reservations/${secondReserveAccount.id}`,
        {
          method: 'PUT',
          headers: ownerHeaders,
          body: JSON.stringify({ amount: 20000 }),
        },
      );
      assert.equal(overReservedGoal.status, 409);
      const accountOverReservation = await fetch(
        `${baseUrl}/${secondReserveGoal.id}/reservations/${reserveAccount.id}`,
        {
          method: 'PUT',
          headers: ownerHeaders,
          body: JSON.stringify({ amount: 5000 }),
        },
      );
      assert.equal(accountOverReservation.status, 409);
      const isolatedReservations = await fetch(
        `${baseUrl}/${reserveGoal.id}/reservations`,
        { headers: otherHeaders },
      );
      assert.equal(isolatedReservations.status, 404);
      const released = await fetch(reserveUrl, {
        method: 'DELETE',
        headers: ownerHeaders,
      });
      assert.equal(released.status, 204);
      assert.equal(
        await GoalReservation.countDocuments({
          goalId: reserveGoal.id,
          accountId: reserveAccount.id,
        }),
        0,
      );
    } finally {
      await new Promise(resolve => server.close(resolve));
      await mongoose.disconnect();
      await replicaSet.stop();
    }
  },
);
