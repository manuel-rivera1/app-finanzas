import jwt from 'jsonwebtoken';

export function createAccessToken(userId) {
  return jwt.sign({}, process.env.JWT_ACCESS_SECRET, {
    subject: userId,
    issuer: 'financontrol-api',
    audience: 'financontrol-mobile',
    expiresIn: '15m',
  });
}

export function requireAuth(req, res, next) {
  const authorization = req.get('authorization') ?? '';
  const match = /^Bearer ([^\s]+)$/.exec(authorization);
  if (!match) {
    return res.status(401).json({ error: 'No autorizado' });
  }

  try {
    const payload = jwt.verify(match[1], process.env.JWT_ACCESS_SECRET, {
      issuer: 'financontrol-api',
      audience: 'financontrol-mobile',
    });
    if (typeof payload === 'string' || typeof payload.sub !== 'string') {
      return res.status(401).json({ error: 'No autorizado' });
    }
    req.user = { id: payload.sub };
    return next();
  } catch (error) {
    if (error instanceof jwt.JsonWebTokenError) {
      return res.status(401).json({ error: 'No autorizado' });
    }
    return next(error);
  }
}
