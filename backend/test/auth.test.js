import assert from 'node:assert/strict';
import test from 'node:test';
import jwt from 'jsonwebtoken';
import { createAccessToken, requireAuth } from '../src/middleware/auth.js';

process.env.JWT_ACCESS_SECRET = 'test-secret-with-at-least-thirty-two-characters';

function responseRecorder() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(body) {
      this.body = body;
      return this;
    },
  };
}

test('access tokens identify their owner and expire after 15 minutes', () => {
  const userId = '507f1f77bcf86cd799439011';
  const token = createAccessToken(userId);
  const payload = jwt.verify(token, process.env.JWT_ACCESS_SECRET, {
    issuer: 'financontrol-api',
    audience: 'financontrol-mobile',
  });

  assert.equal(payload.sub, userId);
  assert.equal(payload.exp - payload.iat, 900);
});

test('authentication rejects missing and invalid bearer tokens', () => {
  for (const authorization of ['', 'Bearer invalid-token']) {
    const req = { get: () => authorization };
    const res = responseRecorder();
    let passedToNext = false;

    requireAuth(req, res, () => {
      passedToNext = true;
    });

    assert.equal(res.statusCode, 401);
    assert.equal(passedToNext, false);
  }
});

test('authentication attaches the user identity from a valid token', () => {
  const userId = '507f1f77bcf86cd799439011';
  const req = { get: () => `Bearer ${createAccessToken(userId)}` };
  const res = responseRecorder();
  let passedToNext = false;

  requireAuth(req, res, () => {
    passedToNext = true;
  });

  assert.equal(passedToNext, true);
  assert.deepEqual(req.user, { id: userId });
});
