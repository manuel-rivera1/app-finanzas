import { createHash, randomBytes } from 'node:crypto';
import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import Session from '../models/Session.js';
import User from '../models/User.js';
import { createAccessToken } from '../middleware/auth.js';

const router = Router();
const sessionLifetimeMs = 30 * 24 * 60 * 60 * 1000;
const emailPattern = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const loginLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 10,
  standardHeaders: true,
  legacyHeaders: false,
});

function hashRefreshToken(token) {
  return createHash('sha256').update(token).digest('hex');
}

async function createSession(userId) {
  const refreshToken = randomBytes(48).toString('base64url');
  await Session.create({
    userId,
    tokenHash: hashRefreshToken(refreshToken),
    expiresAt: new Date(Date.now() + sessionLifetimeMs),
  });
  return refreshToken;
}

async function issueCredentials(user) {
  return {
    accessToken: createAccessToken(user.id),
    expiresIn: 900,
    refreshToken: await createSession(user.id),
    user: { id: user.id, email: user.email },
  };
}

router.post('/register', loginLimiter, async (req, res) => {
  const { email, password } = req.body ?? {};
  if (
    typeof email !== 'string' ||
    !emailPattern.test(email.trim()) ||
    email.length > 254 ||
    typeof password !== 'string' ||
    password.length < 12 ||
    Buffer.byteLength(password, 'utf8') > 72
  ) {
    return res.status(400).json({
      error: 'Ingresa un correo válido y una contraseña de 12 a 72 bytes',
    });
  }

  const normalizedEmail = email.trim().toLowerCase();
  const passwordHash = await bcrypt.hash(password, 12);
  try {
    const user = await User.create({ email: normalizedEmail, passwordHash });
    return res.status(201).json(await issueCredentials(user));
  } catch (error) {
    if (error.code === 11000) {
      return res.status(409).json({ error: 'No se pudo crear la cuenta' });
    }
    throw error;
  }
});

router.post('/login', loginLimiter, async (req, res) => {
  const { email, password } = req.body ?? {};
  if (typeof email !== 'string' || typeof password !== 'string') {
    return res.status(401).json({ error: 'Correo o contraseña incorrectos' });
  }

  const user = await User.findOne({ email: email.trim().toLowerCase() })
    .select('+passwordHash');
  if (!user || !(await bcrypt.compare(password, user.passwordHash))) {
    return res.status(401).json({ error: 'Correo o contraseña incorrectos' });
  }
  return res.json(await issueCredentials(user));
});

router.post('/refresh', async (req, res) => {
  const token = req.body?.refreshToken;
  if (typeof token !== 'string' || token.length > 128) {
    return res.status(401).json({ error: 'Sesión inválida o vencida' });
  }

  const session = await Session.findOneAndDelete({
    tokenHash: hashRefreshToken(token),
    expiresAt: { $gt: new Date() },
  });
  if (!session) {
    return res.status(401).json({ error: 'Sesión inválida o vencida' });
  }

  const user = await User.findById(session.userId);
  if (!user) {
    return res.status(401).json({ error: 'Sesión inválida o vencida' });
  }
  return res.json(await issueCredentials(user));
});

router.post('/logout', async (req, res) => {
  const token = req.body?.refreshToken;
  if (typeof token === 'string' && token.length <= 128) {
    await Session.deleteOne({ tokenHash: hashRefreshToken(token) });
  }
  return res.sendStatus(204);
});

export default router;
