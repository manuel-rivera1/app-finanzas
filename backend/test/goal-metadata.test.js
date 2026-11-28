import assert from 'node:assert/strict';
import test from 'node:test';
import { validGoalMetadata, validGoalOpening } from '../src/goalMetadata.js';

test('goal metadata accepts legacy records and a valid new savings plan', () => {
  assert.equal(validGoalMetadata({}), true);
  assert.equal(validGoalMetadata({ startsOn: '2026-11-28', targetDate: '2027-05-28',
    description: 'Computador', status: 'active', priority: 'high', icon: 'laptop' }), true);
});
test('invalid dates, priorities, icons and invented completion statuses are rejected', () => {
  for (const data of [{startsOn:'2026-02-30'}, {startsOn:'2027-01-01', targetDate:'2026-01-01'},
    {priority:'urgent'}, {status:'completed'}, {icon:'unknown'}, {description:'x'.repeat(501)}]) {
    assert.equal(validGoalMetadata(data), false);
  }
});
test('explicitly clearing optional metadata and archiving a plan are permitted', () => {
  assert.equal(validGoalMetadata({startsOn:'', description:'', status:'archived'}), true);
});
test('versioned goal creation cannot introduce an unlogged opening balance', () => {
  assert.equal(validGoalOpening({savedAmount:0}), true);
  for (const data of [{}, {savedAmount:5000}, {savedAmount:-1}, {savedAmount:'0'}, null]) {
    assert.equal(validGoalOpening(data), false);
  }
});
