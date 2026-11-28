const express = require('express');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const METHODS = [
  { id: 'cash', name: 'Efectivo', simulated: false },
  { id: 'card', name: 'Tarjeta', simulated: true },
  { id: 'qr', name: 'Pago QR', simulated: true },
];

function createStore(file) {
  const cache = new Map();
  if (file) {
    try {
      const persisted = JSON.parse(fs.readFileSync(file, 'utf8'));
      for (const [key, response] of Object.entries(persisted)) cache.set(key, response);
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
    }
  }
  return {
    get: (key) => cache.get(key),
    set: (key, value) => {
      cache.set(key, value);
      if (!file) return;
      fs.mkdirSync(path.dirname(file), { recursive: true });
      const temp = `${file}.${process.pid}.tmp`;
      fs.writeFileSync(temp, JSON.stringify(Object.fromEntries(cache)), { mode: 0o600 });
      fs.renameSync(temp, file);
    },
  };
}

function validateCharge(body) {
  if (!body || !Array.isArray(body.items) || body.items.length < 1 || body.items.length > 200) {
    return { error: 'items debe contener entre 1 y 200 productos.' };
  }
  let totalCents = 0;
  for (const item of body.items) {
    if (!item || typeof item.productId !== 'string' || !item.productId.trim() ||
        typeof item.name !== 'string' || !item.name.trim() || item.name.length > 120 ||
        !Number.isSafeInteger(item.quantity) || item.quantity < 1 || item.quantity > 999 ||
        !Number.isSafeInteger(item.unitPriceCents) || item.unitPriceCents < 0 || item.unitPriceCents > 100000000) {
      return { error: 'Hay un detalle de producto inválido.' };
    }
    totalCents += item.quantity * item.unitPriceCents;
    if (!Number.isSafeInteger(totalCents) || totalCents > 1000000000) return { error: 'El importe excede el máximo permitido.' };
  }
  if (body.method !== 'cash' && body.method !== 'card' && body.method !== 'qr') {
    return { error: 'El medio de pago no está disponible.' };
  }
  if (body.method === 'cash') {
    if (!Number.isSafeInteger(body.amountReceivedCents) || body.amountReceivedCents < totalCents) {
      return { error: 'El efectivo recibido debe ser un importe válido igual o mayor al total.' };
    }
  } else if (body.amountReceivedCents !== undefined && body.amountReceivedCents !== totalCents) {
    return { error: 'El importe de pago no coincide con el total calculado.' };
  }
  return { totalCents };
}

function createApp({ verifyToken, authRequired = false, approvalRate = 0.85, idempotencyFile = null, random = Math.random } = {}) {
  const app = express();
  const store = createStore(idempotencyFile);
  const pending = new Map();
  app.disable('x-powered-by');
  app.use(express.json({ limit: '128kb' }));

  app.get('/api/health', (_req, res) => res.json({ ok: true, service: 'caja-registradora-api', mode: 'simulation' }));
  app.get('/api/payment-methods', (_req, res) => res.json({ ok: true, data: METHODS }));

  app.post('/api/charges', async (req, res, next) => {
    try {
      if (authRequired && !verifyToken) {
        return res.status(503).json({ ok: false, error: { code: 'AUTH_UNAVAILABLE', message: 'La verificación Firebase no está configurada.' } });
      }
      if (verifyToken) {
        const header = req.get('authorization') || '';
        const match = /^Bearer (.+)$/.exec(header);
        if (!match) return res.status(401).json({ ok: false, error: { code: 'UNAUTHENTICATED', message: 'Se requiere un token Firebase válido.' } });
        try {
          req.user = await verifyToken(match[1]);
        } catch (_) {
          return res.status(401).json({ ok: false, error: { code: 'UNAUTHENTICATED', message: 'El token Firebase no es válido o expiró.' } });
        }
      } else {
        req.user = { uid: 'academic-demo' };
      }

      const key = req.get('idempotency-key');
      if (!key || key.length < 16 || key.length > 128) {
        return res.status(400).json({ ok: false, error: { code: 'INVALID_IDEMPOTENCY_KEY', message: 'Envía una clave de idempotencia de 16 a 128 caracteres.' } });
      }
      const checked = validateCharge(req.body);
      if (checked.error) return res.status(400).json({ ok: false, error: { code: 'INVALID_REQUEST', message: checked.error } });

      const cacheKey = `${req.user.uid}:${key}`;
      const fingerprint = crypto.createHash('sha256').update(JSON.stringify(req.body)).digest('hex');
      const cached = store.get(cacheKey);
      if (cached) {
        if (cached.fingerprint !== fingerprint) return res.status(409).json({ ok: false, error: { code: 'IDEMPOTENCY_CONFLICT', message: 'La clave ya se usó para una solicitud distinta.' } });
        return res.status(200).json({ ...cached.response, duplicate: true });
      }
      const active = pending.get(cacheKey);
      if (active) {
        if (active.fingerprint !== fingerprint) return res.status(409).json({ ok: false, error: { code: 'IDEMPOTENCY_CONFLICT', message: 'La clave ya está procesando una solicitud distinta.' } });
        const response = await active.promise;
        return res.status(200).json({ ...response, duplicate: true });
      }

      const operation = (async () => {
        const now = new Date().toISOString();
        let status = 'approved';
        let changeCents = 0;
        if (req.body.method === 'cash') {
          changeCents = req.body.amountReceivedCents - checked.totalCents;
        } else if (random() >= approvalRate) {
          status = 'rejected';
        }
        const result = {
          ok: true,
          data: {
            operationId: crypto.randomUUID(),
            status,
            method: req.body.method,
            totalCents: checked.totalCents,
            amountReceivedCents: req.body.method === 'cash' ? req.body.amountReceivedCents : checked.totalCents,
            changeCents,
            cashierUid: req.user.uid,
            createdAt: now,
            simulated: req.body.method !== 'cash',
          },
          duplicate: false,
        };
        store.set(cacheKey, { fingerprint, response: result });
        return result;
      })();
      pending.set(cacheKey, { fingerprint, promise: operation });
      try {
        const result = await operation;
        return res.status(200).json(result);
      } finally {
        pending.delete(cacheKey);
      }
    } catch (error) {
      next(error);
    }
  });

  app.use((error, _req, res, _next) => {
    if (error instanceof SyntaxError && 'body' in error) {
      return res.status(400).json({ ok: false, error: { code: 'INVALID_JSON', message: 'El cuerpo JSON no es válido.' } });
    }
    return res.status(500).json({ ok: false, error: { code: 'INTERNAL_ERROR', message: 'No se pudo procesar la solicitud.' } });
  });
  return app;
}

module.exports = { createApp, validateCharge };
