const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const request = require('supertest');
const { createApp } = require('../src/app');

function fixture(options = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-central-'));
  const databasePath = path.join(dir, 'minimarket.sqlite');
  const app = createApp({ databasePath, ...options });
  return {
    app,
    databasePath,
    close() {
      app.locals.centralDb.close();
      fs.rmSync(dir, { recursive: true, force: true });
    },
  };
}

const key = () => `central-test-${crypto.randomUUID()}`;
const cashCharge = (productId, price, quantity, idempotencyKey = key()) => ({
  idempotencyKey,
  payload: {
    items: [{ productId, name: 'Nombre enviado por el cajero', quantity, unitPriceCents: price }],
    method: 'cash',
    amountReceivedCents: price * quantity,
  },
});

function authenticatedFixture(options = {}) {
  return fixture({
    authRequired: true,
    verifyToken: async (token) => {
      if (!['admin-token', 'cashier-a-token', 'cashier-b-token'].includes(token)) throw new Error('invalid token');
      return {
        uid: token === 'admin-token' ? 'admin-a' : token.replace('-token', ''),
        name: token === 'admin-token' ? 'Administradora' : token.includes('a-') ? 'Cajera A' : 'Cajero B',
      };
    },
    adminUids: ['admin-a'],
    ...options,
  });
}

test('health, medios y catálogo central responden con 70 productos', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  const health = await request(f.app).get('/api/health');
  assert.equal(health.status, 200);
  assert.equal(health.body.storage, 'sqlite');
  const methods = await request(f.app).get('/api/payment-methods');
  assert.equal(methods.body.data.length, 3);
  const products = await request(f.app).get('/api/products');
  assert.equal(products.body.data.length, 70);
  assert.equal(products.body.data.find((p) => p.id === 'PROD006').stock, 0);
  assert.equal(products.body.data.find((p) => p.id === 'PROD009').stock, 2);
});

test('dos clientes leen el mismo stock; una venta central se ve en historial', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const productA = await request(f.app).get('/api/products/PROD009').set('authorization', 'Bearer cashier-a-token');
  const productB = await request(f.app).get('/api/products/PROD009').set('authorization', 'Bearer cashier-b-token');
  assert.equal(productA.body.data.stock, 2);
  assert.equal(productB.body.data.stock, 2);

  const sale = cashCharge('PROD009', 350, 2);
  const charged = await request(f.app).post('/api/charges')
    .set('authorization', 'Bearer cashier-a-token')
    .set('idempotency-key', sale.idempotencyKey).send(sale.payload);
  assert.equal(charged.status, 200);
  assert.equal(charged.body.data.status, 'approved');
  assert.equal(charged.body.data.cashierUid, 'cashier-a');
  assert.equal(charged.body.data.centralized, true);

  const afterSale = await request(f.app).get('/api/products/PROD009/stock').set('authorization', 'Bearer cashier-b-token');
  assert.equal(afterSale.body.data.stock, 0);
  const history = await request(f.app).get('/api/sales').set('authorization', 'Bearer cashier-b-token');
  assert.equal(history.body.data.length, 1);
  assert.equal(history.body.data[0].cashierUid, 'cashier-a');
  assert.equal(history.body.data[0].details[0].unitPriceCents, 350);
  const summary = await request(f.app).get('/api/sales/summary').set('authorization', 'Bearer cashier-b-token');
  assert.equal(summary.body.data.salesCount, 1);
  assert.equal(summary.body.data.totalCents, 700);
  assert.equal(summary.body.data.byCashier.length, 1);
  assert.equal(summary.body.data.byCashier[0].uid, 'cashier-a');
});

test('ventas de diferentes cajeros se atribuyen al UID verificado y se agrupan', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  for (const [token, expectedUid] of [
    ['cashier-a-token', 'cashier-a'],
    ['cashier-b-token', 'cashier-b'],
  ]) {
    const sale = cashCharge('PROD014', 550, 1);
    const response = await request(f.app).post('/api/charges')
      .set('authorization', `Bearer ${token}`)
      .set('idempotency-key', sale.idempotencyKey).send(sale.payload);
    assert.equal(response.body.data.cashierUid, expectedUid);
  }
  const summary = await request(f.app).get('/api/sales/summary').set('authorization', 'Bearer cashier-a-token');
  assert.equal(summary.body.data.salesCount, 2);
  assert.deepEqual(summary.body.data.byCashier.map((row) => row.uid).sort(), ['cashier-a', 'cashier-b']);
});

test('dos ventas simultáneas de las últimas unidades no provocan stock negativo', async (t) => {
  const f = authenticatedFixture({ approvalRate: 1 });
  t.after(() => f.close());
  const a = cashCharge('PROD009', 350, 2);
  const b = cashCharge('PROD009', 350, 2);
  const [first, second] = await Promise.all([
    request(f.app).post('/api/charges').set('authorization', 'Bearer cashier-a-token')
      .set('idempotency-key', a.idempotencyKey).send(a.payload),
    request(f.app).post('/api/charges').set('authorization', 'Bearer cashier-b-token')
      .set('idempotency-key', b.idempotencyKey).send(b.payload),
  ]);
  assert.equal([first, second].filter((r) => r.status === 200).length, 1);
  const rejectedForStock = [first, second].find((r) => r.status === 409);
  assert.equal(rejectedForStock.body.error.code, 'INSUFFICIENT_STOCK');
  assert.equal(f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD009').stock, 0);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM sales').get().n, 1);
  assert.equal(f.app.locals.centralDb.prepare("SELECT COUNT(*) AS n FROM inventory_movements WHERE type='sale_exit'").get().n, 1);
});

test('inventario central registra responsables, valida stock e impide duplicar movimientos', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const headers = { authorization: 'Bearer admin-token' };
  const body = { productId: 'PROD006', type: 'entry', quantity: 8, requestId: 'entry-request-0001', reason: 'Recepción' };
  const entry = await request(f.app).post('/api/inventory/movements').set(headers).send(body);
  assert.equal(entry.status, 201);
  assert.equal(entry.body.data.product.stock, 8);
  const retry = await request(f.app).post('/api/inventory/movements').set(headers).send(body);
  assert.equal(retry.status, 200);
  assert.equal(retry.body.data.duplicate, true);
  const movements = await request(f.app).get('/api/inventory/movements?productId=PROD006').set(headers);
  assert.equal(movements.body.data.length, 1);
  assert.equal(movements.body.data[0].cashierUid, 'admin-a');
  const tooMuch = await request(f.app).post('/api/inventory/movements').set(headers).send({
    productId: 'PROD006', type: 'manual_exit', quantity: 9, reason: 'Prueba',
  });
  assert.equal(tooMuch.status, 409);
  assert.equal(tooMuch.body.error.code, 'INSUFFICIENT_STOCK');
  assert.equal(f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD006').stock, 8);
  const low = await request(f.app).get('/api/inventory/low-stock').set(headers);
  assert.ok(low.body.data.some((p) => p.id === 'PROD006') === false);
});

test('catalog sync is admin-only, does not overwrite central stock, and updates by stable ID', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const payload = { products: [{
    id: 'manual-product-1', name: 'Producto manual', brand: 'Marca', presentation: '500 ml',
    category: 'Bebidas', priceCents: 499, barcode: null, imagePath: null,
    active: true, stock: 999, minimumStock: 4,
  }] };
  const forbidden = await request(f.app).post('/api/catalog/sync')
    .set('authorization', 'Bearer cashier-a-token').send(payload);
  assert.equal(forbidden.status, 403);
  const first = await request(f.app).post('/api/catalog/sync').set('authorization', 'Bearer admin-token').send(payload);
  assert.equal(first.status, 200);
  assert.equal(first.body.data.inserted, 1);
  assert.equal(f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('manual-product-1').stock, 0);
  const entry = await request(f.app).post('/api/inventory/movements').set('authorization', 'Bearer admin-token').send({
    productId: 'manual-product-1', type: 'entry', quantity: 10, reason: 'Conteo inicial',
  });
  assert.equal(entry.status, 201);
  const changed = await request(f.app).post('/api/catalog/sync').set('authorization', 'Bearer admin-token').send({
    products: [{ ...payload.products[0], priceCents: 550, name: 'Producto editado', stock: 1 }],
  });
  assert.equal(changed.body.data.updated, 1);
  const stored = f.app.locals.centralDb.prepare('SELECT * FROM products WHERE id=?').get('manual-product-1');
  assert.equal(stored.stock, 10);
  assert.equal(stored.price_cents, 550);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM products WHERE id=?').get('manual-product-1').n, 1);
});

test('idempotency survives API restart and does not deduct twice', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-central-restart-'));
  const databasePath = path.join(dir, 'store.sqlite');
  const sale = cashCharge('PROD009', 350, 1, key());
  const firstApp = createApp({ databasePath, approvalRate: 1 });
  const first = await request(firstApp).post('/api/charges')
    .set('idempotency-key', sale.idempotencyKey).send(sale.payload);
  firstApp.locals.centralDb.close();
  const restarted = createApp({ databasePath, approvalRate: 0 });
  const repeated = await request(restarted).post('/api/charges')
    .set('idempotency-key', sale.idempotencyKey).send(sale.payload);
  assert.equal(repeated.body.duplicate, true);
  assert.equal(repeated.body.data.operationId, first.body.data.operationId);
  assert.equal(restarted.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD009').stock, 1);
  assert.equal(restarted.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM sales').get().n, 1);
  restarted.locals.centralDb.close();
  fs.rmSync(dir, { recursive: true, force: true });
});

test('demo inventory seeding is one-time and preserves stock across restarts', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-demo-seed-'));
  const databasePath = path.join(dir, 'store.sqlite');
  const one = createApp({ databasePath });
  const initialMovements = one.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_movements WHERE is_demo=1').get().n;
  one.locals.centralDb.prepare('UPDATE products SET stock=77 WHERE id=?').run('PROD009');
  one.locals.centralDb.close();
  const two = createApp({ databasePath });
  assert.equal(two.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM products WHERE is_demo=1').get().n, 70);
  assert.equal(two.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD009').stock, 77);
  assert.equal(two.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_movements WHERE is_demo=1').get().n, initialMovements);
  two.locals.centralDb.close();
  fs.rmSync(dir, { recursive: true, force: true });
});

test('Firebase verification, cashier attribution and admin permissions are enforced', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const noToken = await request(f.app).get('/api/products');
  assert.equal(noToken.status, 401);
  const invalid = await request(f.app).get('/api/products').set('authorization', 'Bearer invalid');
  assert.equal(invalid.status, 401);
  const session = await request(f.app).get('/api/session').set('authorization', 'Bearer cashier-b-token');
  assert.equal(session.body.data.uid, 'cashier-b');
  assert.equal(session.body.data.isAdmin, false);
  const denied = await request(f.app).post('/api/inventory/movements')
    .set('authorization', 'Bearer cashier-b-token')
    .send({ productId: 'PROD006', type: 'entry', quantity: 2 });
  assert.equal(denied.status, 403);
});

test('failed authentication configuration never approves a charge', async (t) => {
  const f = fixture({ authRequired: true });
  t.after(() => f.close());
  const health = await request(f.app).get('/api/health');
  assert.equal(health.status, 200);
  const sale = cashCharge('PROD011', 450, 1);
  const response = await request(f.app).post('/api/charges').set('idempotency-key', sale.idempotencyKey).send(sale.payload);
  assert.equal(response.status, 503);
  assert.equal(response.body.error.code, 'AUTH_UNAVAILABLE');
});

test('rejected payment, invalid price, and insufficient stock never create a sale', async (t) => {
  const f = fixture({ approvalRate: 0 });
  t.after(() => f.close());
  const rejectedRequest = { ...cashCharge('PROD011', 450, 1), payload: {
    items: [{ productId: 'PROD011', name: 'Harina', quantity: 1, unitPriceCents: 450 }], method: 'qr',
  } };
  const rejected = await request(f.app).post('/api/charges').set('idempotency-key', rejectedRequest.idempotencyKey).send(rejectedRequest.payload);
  assert.equal(rejected.body.data.status, 'rejected');
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM sales').get().n, 0);
  const before = f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD011').stock;
  const badPrice = await request(f.app).post('/api/charges').set('idempotency-key', key()).send({
    items: [{ productId: 'PROD011', name: 'Harina', quantity: 1, unitPriceCents: 1 }], method: 'cash', amountReceivedCents: 1,
  });
  assert.equal(badPrice.status, 409);
  assert.equal(badPrice.body.error.code, 'PRICE_CHANGED');
  const noStock = await request(f.app).post('/api/charges').set('idempotency-key', key()).send({
    items: [{ productId: 'PROD006', name: 'Arroz', quantity: 1, unitPriceCents: 520 }], method: 'cash', amountReceivedCents: 520,
  });
  assert.equal(noStock.status, 409);
  assert.equal(noStock.body.error.code, 'INSUFFICIENT_STOCK');
  assert.equal(f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD011').stock, before);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM sales').get().n, 0);
});

test('catalog sync is stable on repeated calls; local sales can be imported once without stock changes', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const sale = {
    id: 'legacy-sale-1', operationId: 'legacy-operation-1', cashierUid: 'old-cashier',
    cashierName: 'Cajero previo', createdAt: '2025-02-01T10:00:00.000Z', subtotalCents: 900,
    totalCents: 900, method: 'cash', receivedCents: 1000, changeCents: 100,
    details: [{ productId: 'PROD011', name: 'Harina antigua', quantity: 2, unitPriceCents: 450, subtotalCents: 900 }],
  };
  const headers = { authorization: 'Bearer admin-token' };
  const first = await request(f.app).post('/api/sales/import-local').set(headers).send({ sales: [sale] });
  const second = await request(f.app).post('/api/sales/import-local').set(headers).send({ sales: [sale] });
  assert.equal(first.body.data.imported, 1);
  assert.equal(second.body.data.imported, 0);
  assert.equal(second.body.data.skipped, 1);
  assert.equal(f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD011').stock, 4);
  const history = await request(f.app).get('/api/sales').set(headers);
  assert.equal(history.body.data.length, 1);
  assert.equal(history.body.data[0].importedLocal, true);
});
