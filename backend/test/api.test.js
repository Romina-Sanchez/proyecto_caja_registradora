const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const request = require('supertest');
const { createApp } = require('../src/app');
const { openCentralDatabase, initializeDemoInventory } = require('../src/central_database');
const { createGeminiRecognizer } = require('../src/gemini_service');

function fixture(options = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-central-'));
  const databasePath = path.join(dir, 'minimarket.sqlite');
  const app = createApp({ databasePath, adminUids: ['academic-demo'], ...options });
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

async function initializeDemo(f, token) {
  let operation = request(f.app).post('/api/inventory/demo-initialize');
  if (token) operation = operation.set('authorization', `Bearer ${token}`);
  return operation.send({});
}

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
  const initialized = await initializeDemo(f);
  assert.equal(initialized.status, 201);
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

test('el backend completa solo rutas de foto faltantes en semillas demo intactas', (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-images-'));
  const databasePath = path.join(dir, 'minimarket.sqlite');
  let db = openCentralDatabase(databasePath);
  t.after(() => {
    db.close();
    fs.rmSync(dir, { recursive: true, force: true });
  });
  initializeDemoInventory(db);
  db.prepare("UPDATE products SET image_path=NULL, stock=77 WHERE id='PROD054'").run();
  db.prepare("UPDATE products SET image_path='custom/local.jpg' WHERE id='PROD035'").run();
  db.close();

  db = openCentralDatabase(databasePath);
  const cocaCola = db.prepare("SELECT image_path, stock, price_cents FROM products WHERE id='PROD054'").get();
  const sublime = db.prepare("SELECT image_path FROM products WHERE id='PROD035'").get();
  assert.equal(cocaCola.image_path, 'assets/images/products/PROD054_coca_cola_15l.jpg');
  assert.equal(cocaCola.stock, 77);
  assert.equal(cocaCola.price_cents, 750);
  assert.equal(sublime.image_path, 'custom/local.jpg');
});

test('dos clientes leen el mismo stock; una venta central se ve en historial', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  await initializeDemo(f, 'admin-token');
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
  await initializeDemo(f, 'admin-token');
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

test('sincroniza ventas offline una sola vez, conserva precio y señala faltantes de stock', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  await initializeDemo(f, 'admin-token');
  const sale = {
    id: 'offline-sale-00000001',
    operationId: 'offline-sale-00000001',
    cashierUid: 'spoofed-user',
    cashierName: 'Nombre no verificado',
    createdAt: new Date().toISOString(),
    subtotalCents: 1047,
    totalCents: 1047,
    method: 'card',
    receivedCents: 1047,
    changeCents: 0,
    details: [{
      productId: 'PROD009', name: 'Fideos spaghetti', brand: 'Don Vittorio',
      presentation: '500 g', category: 'Abarrotes', quantity: 3,
      unitPriceCents: 349, subtotalCents: 1047,
    }],
  };
  const route = () => request(f.app).post('/api/sales/sync-offline')
    .set('authorization', 'Bearer cashier-a-token')
    .send({ deviceId: 'terminal-a', sales: [sale] });
  const first = await route();
  assert.equal(first.status, 200);
  assert.equal(first.body.data.receipts[0].duplicate, false);
  assert.equal(first.body.data.conflicts[0].shortageQuantity, 1);
  const stored = f.app.locals.centralDb.prepare('SELECT * FROM sales WHERE id=?').get(sale.id);
  assert.equal(stored.cashier_uid, 'cashier-a');
  assert.equal(stored.cashier_name, 'Cajera A');
  assert.equal(stored.device_id, 'terminal-a');
  const detail = f.app.locals.centralDb.prepare('SELECT * FROM sale_details WHERE sale_id=?').get(sale.id);
  assert.equal(detail.unit_price_cents, 349);
  assert.equal(f.app.locals.centralDb.prepare("SELECT stock FROM products WHERE id='PROD009'").get().stock, 0);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_conflicts WHERE sale_id=?').get(sale.id).n, 1);

  const retry = await route();
  assert.equal(retry.status, 200);
  assert.equal(retry.body.data.receipts[0].duplicate, true);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM sales WHERE id=?').get(sale.id).n, 1);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_conflicts WHERE sale_id=?').get(sale.id).n, 1);
});

test('rechaza ventas offline con datos inconsistentes y solo admin puede resolver conflictos', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  await initializeDemo(f, 'admin-token');
  const invalid = await request(f.app).post('/api/sales/sync-offline')
    .set('authorization', 'Bearer cashier-a-token')
    .send({ deviceId: 'terminal-a', sales: [{ id: 'bad-sale-000000001', operationId: 'bad-sale-000000001' }] });
  assert.equal(invalid.status, 400);

  const conflict = f.app.locals.centralDb.prepare(`INSERT INTO inventory_conflicts
    (sale_id,product_id,product_name,requested_quantity,available_stock,shortage_quantity,
     cashier_uid,cashier_name,device_id,created_at)
    VALUES('sale-1','PROD009','Fideos',2,1,1,'cashier-a','Cajero A','terminal-a',?)`)
    .run(new Date().toISOString());
  const forbidden = await request(f.app).post(`/api/inventory/conflicts/${conflict.lastInsertRowid}/resolve`)
    .set('authorization', 'Bearer cashier-a-token').send({});
  assert.equal(forbidden.status, 403);
  const resolved = await request(f.app).post(`/api/inventory/conflicts/${conflict.lastInsertRowid}/resolve`)
    .set('authorization', 'Bearer admin-token').send({});
  assert.equal(resolved.status, 200);
  const pending = await request(f.app).get('/api/inventory/conflicts').set('authorization', 'Bearer cashier-a-token');
  assert.equal(pending.body.data.length, 0);
});

test('una respuesta perdida después de un cobro online no duplica la venta al sincronizar offline', async (t) => {
  const f = authenticatedFixture({ approvalRate: 1 });
  t.after(() => f.close());
  await initializeDemo(f, 'admin-token');
  const saleId = 'offline-charge-key-0001';
  const charge = cashCharge('PROD014', 550, 1, saleId);
  const charged = await request(f.app).post('/api/charges')
    .set('authorization', 'Bearer cashier-a-token')
    .set('idempotency-key', saleId)
    .send(charge.payload);
  assert.equal(charged.body.data.operationId, saleId);

  const synced = await request(f.app).post('/api/sales/sync-offline')
    .set('authorization', 'Bearer cashier-a-token')
    .send({
      deviceId: 'terminal-a',
      sales: [{
        id: saleId, operationId: saleId, createdAt: charged.body.data.createdAt,
        subtotalCents: 550, totalCents: 550, method: 'cash',
        receivedCents: 550, changeCents: 0,
        details: [{ productId: 'PROD014', name: 'Atún en agua', quantity: 1,
          unitPriceCents: 550, subtotalCents: 550 }],
      }],
    });
  assert.equal(synced.status, 200);
  assert.equal(synced.body.data.receipts[0].duplicate, true);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM sales WHERE id=?').get(saleId).n, 1);
  assert.equal(f.app.locals.centralDb.prepare("SELECT stock FROM products WHERE id='PROD014'").get().stock, 40);
});

test('dos ventas simultáneas de las últimas unidades no provocan stock negativo', async (t) => {
  const f = authenticatedFixture({ approvalRate: 1 });
  t.after(() => f.close());
  await initializeDemo(f, 'admin-token');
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
  await initializeDemo(f, 'admin-token');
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
  await initializeDemo({ app: firstApp });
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

test('el servidor no inicializa el stock demo al arrancar; el estado persiste tras reinicio', async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'caja-demo-seed-'));
  const databasePath = path.join(dir, 'store.sqlite');
  const one = createApp({ databasePath });
  assert.equal(one.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM products').get().n, 0);
  const initialized = await initializeDemo({ app: one });
  assert.equal(initialized.status, 201);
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
  await initializeDemo(f);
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
  await initializeDemo(f, 'admin-token');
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

test('la primera inicialización demo crea stock y movimientos identificados', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  const before = f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM products').get().n;
  assert.equal(before, 0);
  const response = await initializeDemo(f);
  assert.equal(response.status, 201);
  assert.equal(response.body.data.alreadyInitialized, false);
  assert.equal(response.body.data.productsAdded, 70);
  assert.equal(response.body.data.stockInitialized, 70);
  assert.ok(response.body.data.movementsCreated > 0);
  const movement = f.app.locals.centralDb.prepare(
    "SELECT * FROM inventory_movements WHERE product_id='PROD009'",
  ).get();
  assert.equal(movement.type, 'adjustment');
  assert.equal(movement.stock_before, 0);
  assert.equal(movement.stock_after, 2);
  assert.equal(movement.is_demo, 1);
  assert.match(movement.reason, /Inicialización.*demo/i);
});

test('la segunda inicialización demo es idempotente y no duplica movimientos', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  await initializeDemo(f);
  const before = f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_movements WHERE is_demo=1').get().n;
  const second = await initializeDemo(f);
  assert.equal(second.status, 200);
  assert.equal(second.body.data.alreadyInitialized, true);
  assert.equal(second.body.data.movementsCreated, 0);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_movements WHERE is_demo=1').get().n, before);
});

test('un cajero sin permisos no puede inicializar stock demo', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const response = await initializeDemo(f, 'cashier-a-token');
  assert.equal(response.status, 403);
  assert.equal(response.body.error.code, 'ADMIN_REQUIRED');
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM products').get().n, 0);
});

test('la inicialización conserva existencias centrales existentes', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  f.app.locals.centralDb.prepare(`
    INSERT INTO products
      (id,name,brand,presentation,category,price_cents,active,stock,minimum_stock,is_demo,updated_at)
    VALUES ('PROD009','Fideos spaghetti','Don Vittorio','500 g','Abarrotes',350,1,77,3,1,?)
  `).run(new Date().toISOString());
  const response = await initializeDemo(f);
  assert.equal(response.status, 201);
  assert.equal(f.app.locals.centralDb.prepare('SELECT stock FROM products WHERE id=?').get('PROD009').stock, 77);
  assert.equal(f.app.locals.centralDb.prepare('SELECT minimum_stock FROM products WHERE id=?').get('PROD009').minimum_stock, 3);
  assert.equal(f.app.locals.centralDb.prepare("SELECT COUNT(*) AS n FROM inventory_movements WHERE product_id='PROD009'").get().n, 0);
});

test('la inicialización conserva movimientos e historial de ventas previos', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  const db = f.app.locals.centralDb;
  db.prepare(`
    INSERT INTO products
      (id,name,brand,presentation,category,price_cents,active,stock,minimum_stock,is_demo,updated_at)
    VALUES ('PROD011','Harina sin preparar','Nicolini','1 kg','Abarrotes',450,1,0,5,1,?)
  `).run(new Date().toISOString());
  db.prepare(`
    INSERT INTO inventory_movements
      (product_id,type,quantity,stock_before,stock_after,created_at,cashier_uid,cashier_name,reason,is_demo)
    VALUES ('PROD011','sale_exit',1,1,0,?,'old-cashier','Cajero histórico','Venta previa',0)
  `).run('2025-01-01T12:00:00.000Z');
  db.prepare(`
    INSERT INTO sales(id,payment_operation_id,cashier_uid,cashier_name,created_at,subtotal_cents,total_cents,method,status)
    VALUES ('legacy-1','legacy-op-1','old-cashier','Cajero histórico','2025-01-01T12:00:00.000Z',450,450,'cash','approved')
  `).run();
  const movementBefore = db.prepare("SELECT * FROM inventory_movements WHERE product_id='PROD011'").get();
  const response = await initializeDemo(f);
  assert.equal(response.status, 201);
  assert.deepEqual(db.prepare("SELECT * FROM inventory_movements WHERE product_id='PROD011'").get(), movementBefore);
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM sales WHERE id=?').get('legacy-1').n, 1);
  assert.equal(db.prepare("SELECT stock FROM products WHERE id='PROD011'").get().stock, 0);
});

test('solicitudes simultáneas producen una sola inicialización central', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  const [a, b] = await Promise.all([initializeDemo(f), initializeDemo(f)]);
  assert.deepEqual([a.status, b.status].sort(), [200, 201]);
  assert.equal([a, b].filter((r) => r.body.data.alreadyInitialized === false).length, 1);
  const movements = f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_movements WHERE is_demo=1').get().n;
  assert.equal(movements, a.body.data.movementsCreated + b.body.data.movementsCreated);
});

test('un error SQLite revierte toda la inicialización demo', async (t) => {
  const f = fixture();
  t.after(() => f.close());
  f.app.locals.centralDb.exec(`
    CREATE TRIGGER fail_demo_movements
    BEFORE INSERT ON inventory_movements WHEN NEW.is_demo=1
    BEGIN SELECT RAISE(ABORT, 'simulated database error'); END;
  `);
  const response = await initializeDemo(f);
  assert.equal(response.status, 500);
  assert.equal(response.body.error.code, 'INTERNAL_ERROR');
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM products').get().n, 0);
  assert.equal(f.app.locals.centralDb.prepare('SELECT value FROM settings WHERE key=?').get('demo_inventory_v1'), undefined);
  assert.equal(f.app.locals.centralDb.prepare('SELECT COUNT(*) AS n FROM inventory_movements').get().n, 0);
});
const validRecognitionRequest = {
  mimeType: 'image/jpeg',
  imageBase64: Buffer.from('photo-bytes').toString('base64'),
  objectsDetected: 1,
  products: [{
    id: 'PROD027',
    name: 'Gaseosa cola',
    brand: 'Coca-Cola',
    presentation: '500 ml',
    category: 'Bebidas',
  }],
};

test('reconocimiento Gemini requiere sesión Firebase válida', async (t) => {
  const f = authenticatedFixture({
    recognizeProducts: async () => ({
      status: 'NOT_FOUND',
      matched_product_ids: [],
      ambiguous_candidates: [],
      confidence: 0,
      detected_description: '',
    }),
  });
  t.after(() => f.close());
  const response = await request(f.app).post('/api/recognition/products')
    .send(validRecognitionRequest);
  assert.equal(response.status, 401);
  assert.equal(response.body.error.code, 'UNAUTHENTICATED');
});

test('proxy Gemini autenticado valida la foto y devuelve la coincidencia', async (t) => {
  let received;
  const f = authenticatedFixture({
    recognizeProducts: async (input) => {
      received = input;
      return {
        status: 'MATCH',
        matched_product_ids: ['PROD027'],
        ambiguous_candidates: [],
        confidence: 0.94,
        detected_description: 'Envase visible.',
      };
    },
  });
  t.after(() => f.close());
  const response = await request(f.app).post('/api/recognition/products')
    .set('authorization', 'Bearer cashier-a-token')
    .send(validRecognitionRequest);
  assert.equal(response.status, 200);
  assert.deepEqual(received.products.map((product) => product.id), ['PROD027']);
  assert.equal(received.mimeType, 'image/jpeg');
  assert.equal(response.body.data.matched_product_ids[0], 'PROD027');
});

test('proxy Gemini informa cuando el servidor no tiene clave configurada', async (t) => {
  const f = authenticatedFixture();
  t.after(() => f.close());
  const response = await request(f.app).post('/api/recognition/products')
    .set('authorization', 'Bearer cashier-a-token')
    .send(validRecognitionRequest);
  assert.equal(response.status, 503);
  assert.equal(response.body.error.code, 'GEMINI_UNAVAILABLE');
});

test('proxy Gemini rechaza imágenes inválidas y oculta errores del proveedor', async (t) => {
  const f = authenticatedFixture({
    recognizeProducts: async () => {
      throw new Error('upstream details must not reach the client');
    },
  });
  t.after(() => f.close());
  const invalid = await request(f.app).post('/api/recognition/products')
    .set('authorization', 'Bearer cashier-a-token')
    .send({ ...validRecognitionRequest, imageBase64: '!!!' });
  assert.equal(invalid.status, 400);
  assert.equal(invalid.body.error.code, 'INVALID_RECOGNITION_REQUEST');

  const failed = await request(f.app).post('/api/recognition/products')
    .set('authorization', 'Bearer cashier-a-token')
    .send(validRecognitionRequest);
  assert.equal(failed.status, 502);
  assert.equal(failed.body.error.code, 'GEMINI_UPSTREAM_ERROR');
  assert.doesNotMatch(JSON.stringify(failed.body), /upstream details/);
});


test('el servicio Gemini usa credencial del servidor y filtra IDs fuera del catálogo', async () => {
  let sent;
  const recognizer = createGeminiRecognizer({
    apiKey: 'server-side-test-value',
    model: 'test-model',
    fetchImpl: async (url, options) => {
      sent = { url: String(url), options };
      return new Response(JSON.stringify({
        candidates: [{
          content: {
            parts: [{
              text: JSON.stringify({
                status: 'MATCH',
                matched_product_ids: ['PROD027', 'UNKNOWN'],
                ambiguous_candidates: ['PROD027', 'UNKNOWN'],
                confidence: 1.2,
                detected_description: 'Bebida.',
              }),
            }],
          },
        }],
      }), { status: 200 });
    },
  });
  const result = await recognizer({
    imageBase64: Buffer.from('photo').toString('base64'),
    mimeType: 'image/jpeg',
    products: [{ id: 'PROD027', name: 'Gaseosa', brand: 'Marca', presentation: '500 ml', category: 'Bebidas' }],
    objectsDetected: 1,
  });
  assert.equal(sent.url, 'https://generativelanguage.googleapis.com/v1beta/models/test-model:generateContent');
  assert.equal(sent.options.headers['x-goog-api-key'], 'server-side-test-value');
  assert.deepEqual(result.matched_product_ids, ['PROD027']);
  assert.deepEqual(result.ambiguous_candidates, ['PROD027']);
  assert.equal(result.confidence, 1);
});
