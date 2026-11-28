const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const request = require('supertest');
const { createApp } = require('../src/app');

const cart = [{ productId: 'P1', name: 'Leche', quantity: 2, unitPriceCents: 450 }];
const key = () => `test-idempotency-${crypto.randomUUID()}`;
const crypto = require('node:crypto');

test('health y medios de pago responden JSON', async () => {
  const app = createApp();
  assert.equal((await request(app).get('/api/health')).body.data, undefined);
  assert.equal((await request(app).get('/api/health')).body.mode, 'simulation');
  const methods = await request(app).get('/api/payment-methods');
  assert.equal(methods.body.data.length, 3);
  assert.equal(methods.body.data.find((m) => m.id === 'card').simulated, true);
});

test('efectivo aprobado calcula vuelto en el servidor', async () => {
  const app = createApp({ approvalRate: 0 });
  const response = await request(app).post('/api/charges').set('idempotency-key', key())
    .send({ items: cart, method: 'cash', amountReceivedCents: 1200 });
  assert.equal(response.status, 200);
  assert.equal(response.body.data.totalCents, 900);
  assert.equal(response.body.data.changeCents, 300);
  assert.equal(response.body.data.status, 'approved');
});

test('tarjeta puede ser aprobada o rechazada solo por API', async () => {
  const approved = await request(createApp({ approvalRate: 1 })).post('/api/charges')
    .set('idempotency-key', key()).send({ items: cart, method: 'card' });
  const rejected = await request(createApp({ approvalRate: 0 })).post('/api/charges')
    .set('idempotency-key', key()).send({ items: cart, method: 'qr' });
  assert.equal(approved.body.data.status, 'approved');
  assert.equal(rejected.body.data.status, 'rejected');
  assert.equal(rejected.body.data.simulated, true);
});

test('valida importes e idempotencia', async () => {
  const app = createApp();
  const shortCash = await request(app).post('/api/charges').set('idempotency-key', key())
    .send({ items: cart, method: 'cash', amountReceivedCents: 100 });
  assert.equal(shortCash.status, 400);
  const noKey = await request(app).post('/api/charges').send({ items: cart, method: 'card' });
  assert.equal(noKey.status, 400);
  const idem = key();
  const payload = { items: cart, method: 'card' };
  const first = await request(app).post('/api/charges').set('idempotency-key', idem).send(payload);
  const second = await request(app).post('/api/charges').set('idempotency-key', idem).send(payload);
  assert.equal(second.body.data.operationId, first.body.data.operationId);
  assert.equal(second.body.duplicate, true);
  const conflict = await request(app).post('/api/charges').set('idempotency-key', idem)
    .send({ items: cart, method: 'cash', amountReceivedCents: 1000 });
  assert.equal(conflict.status, 409);
  assert.equal(conflict.body.error.code, 'IDEMPOTENCY_CONFLICT');
});

test('Firebase token se exige cuando se configura el verificador', async () => {
  const app = createApp({ verifyToken: async (token) => {
    if (token !== 'valid') throw new Error('invalid token');
    return { uid: 'cashier-1' };
  } });
  const missing = await request(app).post('/api/charges').set('idempotency-key', key())
    .send({ items: cart, method: 'card' });
  assert.equal(missing.status, 401);
  const valid = await request(app).post('/api/charges').set('authorization', 'Bearer valid')
    .set('idempotency-key', key()).send({ items: cart, method: 'card' });
  assert.equal(valid.body.data.cashierUid, 'cashier-1');
});

test('la API sin Firebase configurado no aprueba cobros', async () => {
  const app = createApp({ authRequired: true });
  const health = await request(app).get('/api/health');
  assert.equal(health.status, 200);
  const response = await request(app).post('/api/charges').set('idempotency-key', key())
    .send({ items: cart, method: 'card' });
  assert.equal(response.status, 503);
  assert.equal(response.body.error.code, 'AUTH_UNAVAILABLE');
});

test('la idempotencia queda conservada al reiniciar el proceso', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-api-'));
  const file = path.join(dir, 'idempotency.json');
  try {
    const idem = key();
    const payload = { items: cart, method: 'card' };
    const first = await request(createApp({ approvalRate: 1, idempotencyFile: file }))
      .post('/api/charges').set('idempotency-key', idem).send(payload);
    const afterRestart = await request(createApp({ approvalRate: 0, idempotencyFile: file }))
      .post('/api/charges').set('idempotency-key', idem).send(payload);
    assert.equal(afterRestart.body.data.operationId, first.body.data.operationId);
    assert.equal(afterRestart.body.data.status, 'approved');
    assert.equal(afterRestart.body.duplicate, true);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
