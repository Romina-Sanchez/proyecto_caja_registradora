const express = require('express');
const crypto = require('node:crypto');
const path = require('node:path');
const {
  openCentralDatabase,
  inTransaction,
  initializeDemoInventory,
  productJson,
  saleJson,
} = require('./central_database');
const { validateRecognitionRequest } = require('./gemini_service');

const METHODS = [
  { id: 'cash', name: 'Efectivo', simulated: false },
  { id: 'card', name: 'Tarjeta', simulated: true },
  { id: 'qr', name: 'Pago QR', simulated: true },
];
const isText = (value, max = 120) => typeof value === 'string' && value.trim().length > 0 && value.length <= max;
const integer = (value, min = 0, max = Number.MAX_SAFE_INTEGER) => Number.isSafeInteger(value) && value >= min && value <= max;
const respondError = (res, status, code, message, extra = {}) =>
  res.status(status).json({ ok: false, error: { code, message, ...extra } });

function validateCharge(body) {
  if (!body || !Array.isArray(body.items) || body.items.length < 1 || body.items.length > 200) {
    return { error: 'items debe contener entre 1 y 200 productos.' };
  }
  let totalCents = 0;
  for (const item of body.items) {
    if (!item || !isText(item.productId) || !isText(item.name) ||
        !integer(item.quantity, 1, 999) || !integer(item.unitPriceCents, 0, 100000000)) {
      return { error: 'Hay un detalle de producto inválido.' };
    }
    totalCents += item.quantity * item.unitPriceCents;
    if (!Number.isSafeInteger(totalCents) || totalCents > 1000000000) {
      return { error: 'El importe excede el máximo permitido.' };
    }
  }
  if (!['cash', 'card', 'qr'].includes(body.method)) {
    return { error: 'El medio de pago no está disponible.' };
  }
  if (body.deviceId !== undefined && !isText(body.deviceId, 128)) {
    return { error: 'El identificador de la caja no es válido.' };
  }
  if (body.method === 'cash' && !integer(body.amountReceivedCents, totalCents, 1000000000)) {
    return { error: 'El efectivo recibido debe ser un importe válido igual o mayor al total.' };
  }
  if (body.method !== 'cash' && body.amountReceivedCents !== undefined &&
      body.amountReceivedCents !== totalCents) {
    return { error: 'El importe de pago no coincide con el total calculado.' };
  }
  return { totalCents };
}

function createApp({
  verifyToken,
  authRequired = false,
  approvalRate = 0.85,
  databasePath = ':memory:',
  legacyIdempotencyFile = null,
  adminUids,
  random = Math.random,
  recognizeProducts = null,
} = {}) {
  if (!Number.isFinite(approvalRate) || approvalRate < 0 || approvalRate > 1) {
    throw new Error('approvalRate debe estar entre 0 y 1.');
  }
  const db = openCentralDatabase(databasePath);
  if (legacyIdempotencyFile) importLegacyIdempotency(db, legacyIdempotencyFile);
  const admins = new Set(adminUids ?? (authRequired ? [] : ['academic-demo']));
  const app = express();
  app.locals.centralDb = db;
  app.disable('x-powered-by');
  app.use(express.json({ limit: '5mb' }));

  const authenticate = async (req, res, next) => {
    try {
      if (authRequired && !verifyToken) {
        return respondError(res, 503, 'AUTH_UNAVAILABLE', 'La verificación Firebase no está configurada.');
      }
      if (verifyToken) {
        const match = /^Bearer (.+)$/.exec(req.get('authorization') || '');
        if (!match) return respondError(res, 401, 'UNAUTHENTICATED', 'Se requiere un token Firebase válido.');
        try {
          const verified = await verifyToken(match[1]);
          if (!verified?.uid) return respondError(res, 401, 'UNAUTHENTICATED', 'El token Firebase no contiene un UID válido.');
          req.user = { uid: verified.uid, name: verified.name || verified.displayName || verified.email || verified.uid };
        } catch (_) {
          return respondError(res, 401, 'UNAUTHENTICATED', 'El token Firebase no es válido o expiró.');
        }
      } else {
        req.user = { uid: 'academic-demo', name: 'Cajero de demostración' };
      }
      return next();
    } catch (error) {
      return next(error);
    }
  };
  const adminOnly = (req, res, next) => {
    if (!admins.has(req.user.uid)) return respondError(res, 403, 'ADMIN_REQUIRED', 'Esta operación requiere un cajero administrador configurado en ADMIN_UIDS.');
    return next();
  };
  const privateRoute = (handler, admin = false) => [authenticate, ...(admin ? [adminOnly] : []), handler];

  app.get('/api/health', (_req, res) => res.json({
    ok: true,
    service: 'caja-registradora-api',
    mode: 'simulation',
    storage: 'sqlite',
    dataVersion: db.prepare('PRAGMA user_version').get().user_version,
  }));
  app.get('/api/payment-methods', (_req, res) => res.json({ ok: true, data: METHODS }));
  app.get('/api/session', ...privateRoute((req, res) => res.json({
    ok: true,
    data: { uid: req.user.uid, displayName: req.user.name, isAdmin: admins.has(req.user.uid) },
  })));

  app.post('/api/inventory/demo-initialize', ...privateRoute((req, res) => {
    const result = initializeDemoInventory(db);
    return res.status(result.alreadyInitialized ? 200 : 201).json({
      ok: true,
      data: result,
    });
  }, true));

  app.post('/api/recognition/products', ...privateRoute(async (req, res) => {
    const validation = validateRecognitionRequest(req.body);
    if (!validation.value) {
      return respondError(res, 400, 'INVALID_RECOGNITION_REQUEST', validation.error);
    }
    if (!recognizeProducts) {
      return respondError(res, 503, 'GEMINI_UNAVAILABLE', 'El reconocimiento visual no está configurado en el servidor.');
    }
    try {
      const result = await recognizeProducts(validation.value);
      return res.json({ ok: true, data: result });
    } catch (_) {
      return respondError(res, 502, 'GEMINI_UPSTREAM_ERROR', 'No se pudo completar el reconocimiento visual.');
    }
  }));
  app.get('/api/products', ...privateRoute((req, res) => {
    const includeInactive = req.query.includeInactive === 'true' && admins.has(req.user.uid);
    const rows = db.prepare(`SELECT * FROM products ${includeInactive ? '' : 'WHERE active = 1'} ORDER BY category COLLATE NOCASE, name COLLATE NOCASE`).all();
    res.json({ ok: true, data: rows.map(productJson) });
  }));
  app.get('/api/products/:id', ...privateRoute((req, res) => {
    const row = db.prepare('SELECT * FROM products WHERE id = ?').get(req.params.id);
    if (!row || (row.active !== 1 && !admins.has(req.user.uid))) return respondError(res, 404, 'PRODUCT_NOT_FOUND', 'Producto no encontrado.');
    res.json({ ok: true, data: productJson(row) });
  }));
  app.get('/api/products/:id/stock', ...privateRoute((req, res) => {
    const row = db.prepare('SELECT id, stock, minimum_stock, active FROM products WHERE id = ?').get(req.params.id);
    if (!row || row.active !== 1) return respondError(res, 404, 'PRODUCT_NOT_FOUND', 'Producto no encontrado.');
    res.json({ ok: true, data: { productId: row.id, stock: row.stock, minimumStock: row.minimum_stock } });
  }));

  app.post('/api/catalog/sync', ...privateRoute((req, res) => {
    if (!Array.isArray(req.body?.products) || req.body.products.length > 500) {
      return respondError(res, 400, 'INVALID_REQUEST', 'products debe ser una lista de hasta 500 productos.');
    }
    const synced = inTransaction(db, () => {
      let inserted = 0;
      let updated = 0;
      const now = new Date().toISOString();
      const insert = db.prepare(`INSERT OR IGNORE INTO products
        (id, name, brand, presentation, category, price_cents, barcode, image_path,
         active, stock, minimum_stock, is_demo, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?)`);
      const update = db.prepare(`UPDATE products SET name=?, brand=?, presentation=?, category=?,
        price_cents=?, barcode=?, image_path=?, active=?, minimum_stock=?, updated_at=? WHERE id=?`);
      for (const p of req.body.products) {
        if (!validProduct(p)) throw Object.assign(new Error('Producto inválido en la sincronización.'), { status: 400, code: 'INVALID_PRODUCT' });
        const created = insert.run(p.id, p.name.trim(), p.brand ?? '', p.presentation ?? '', p.category.trim(),
          p.priceCents, p.barcode || null, p.imagePath || null, p.active === false ? 0 : 1,
          p.minimumStock ?? 0, p.demo === true ? 1 : 0, now);
        if (created.changes === 1) inserted++;
        else {
          const changed = update.run(p.name.trim(), p.brand ?? '', p.presentation ?? '', p.category.trim(),
            p.priceCents, p.barcode || null, p.imagePath || null, p.active === false ? 0 : 1,
            p.minimumStock ?? 0, now, p.id);
          if (changed.changes === 1) updated++;
        }
      }
      return { inserted, updated, total: db.prepare('SELECT COUNT(*) AS n FROM products WHERE active=1').get().n };
    });
    res.json({ ok: true, data: synced });
  }, true));

  app.patch('/api/products/:id', ...privateRoute((req, res) => {
    const p = req.body;
    if (!validProduct({ ...p, id: req.params.id })) return respondError(res, 400, 'INVALID_PRODUCT', 'Los datos del producto no son válidos.');
    const result = db.prepare(`UPDATE products SET name=?, brand=?, presentation=?, category=?, price_cents=?,
      barcode=?, image_path=?, active=?, minimum_stock=?, updated_at=? WHERE id=?`).run(
      p.name.trim(), p.brand ?? '', p.presentation ?? '', p.category.trim(), p.priceCents,
      p.barcode || null, p.imagePath || null, p.active === false ? 0 : 1, p.minimumStock ?? 0,
      new Date().toISOString(), req.params.id,
    );
    if (!result.changes) return respondError(res, 404, 'PRODUCT_NOT_FOUND', 'Producto no encontrado.');
    res.json({ ok: true, data: productJson(db.prepare('SELECT * FROM products WHERE id=?').get(req.params.id)) });
  }, true));

  app.get('/api/inventory/movements', ...privateRoute((req, res) => {
    const where = [];
    const args = [];
    if (req.query.productId) { where.push('m.product_id=?'); args.push(req.query.productId); }
    if (req.query.from) { where.push('m.created_at>=?'); args.push(req.query.from); }
    if (req.query.to) { where.push('m.created_at<?'); args.push(req.query.to); }
    if (req.query.includeDemo !== 'true') where.push('m.is_demo=0');
    const rows = db.prepare(`SELECT m.*, p.name AS product_name FROM inventory_movements m
      JOIN products p ON p.id=m.product_id ${where.length ? `WHERE ${where.join(' AND ')}` : ''}
      ORDER BY m.created_at DESC, m.id DESC LIMIT 1000`).all(...args);
    res.json({ ok: true, data: rows.map(movementJson) });
  }));
  app.get('/api/inventory/low-stock', ...privateRoute((_req, res) => {
    const rows = db.prepare(`SELECT * FROM products WHERE active=1 AND
      (stock=0 OR (minimum_stock>0 AND stock<=minimum_stock)) ORDER BY stock, name COLLATE NOCASE`).all();
    res.json({ ok: true, data: rows.map(productJson) });
  }));
  app.get('/api/inventory/conflicts', ...privateRoute((req, res) => {
    const includeResolved = req.query.includeResolved === 'true' && admins.has(req.user.uid);
    const rows = db.prepare(`SELECT * FROM inventory_conflicts ${includeResolved ? '' : 'WHERE resolved_at IS NULL'}
      ORDER BY created_at DESC, id DESC LIMIT 500`).all();
    res.json({ ok: true, data: rows.map(conflictJson) });
  }));
  app.post('/api/inventory/conflicts/:id/resolve', ...privateRoute((req, res) => {
    const id = Number(req.params.id);
    if (!integer(id, 1)) return respondError(res, 400, 'INVALID_CONFLICT', 'El conflicto indicado no es válido.');
    const result = db.prepare('UPDATE inventory_conflicts SET resolved_at=? WHERE id=? AND resolved_at IS NULL')
      .run(new Date().toISOString(), id);
    if (!result.changes) return respondError(res, 404, 'CONFLICT_NOT_FOUND', 'El conflicto ya fue revisado o no existe.');
    res.json({ ok: true, data: { id, resolved: true } });
  }, true));
  app.post('/api/inventory/movements', ...privateRoute((req, res) => {
    const { productId, type, quantity, targetStock, reason = '', requestId } = req.body ?? {};
    if (!isText(productId) || !['entry', 'manual_exit', 'adjustment'].includes(type) ||
        (type === 'adjustment' ? !integer(targetStock) : !integer(quantity, 1, 1000000)) ||
        (type !== 'entry' && !isText(reason, 500)) ||
        (requestId !== undefined && !isText(requestId, 128))) {
      return respondError(res, 400, 'INVALID_MOVEMENT', 'Los datos del movimiento o su motivo no son válidos.');
    }
    const result = inTransaction(db, () => {
      if (requestId) {
        const previous = db.prepare(`SELECT m.*, p.name AS product_name FROM inventory_movements m
          JOIN products p ON p.id=m.product_id WHERE m.request_id=?`).get(requestId);
        if (previous) return { duplicate: true, movement: movementJson(previous) };
      }
      const product = db.prepare('SELECT * FROM products WHERE id=? AND active=1').get(productId);
      if (!product) throw Object.assign(new Error('Producto no encontrado.'), { status: 404, code: 'PRODUCT_NOT_FOUND' });
      const before = product.stock;
      const after = type === 'entry' ? before + quantity
        : type === 'manual_exit' ? before - quantity : targetStock;
      if (!Number.isSafeInteger(after) || after < 0) {
        throw Object.assign(new Error(`Stock insuficiente: hay ${before} unidades disponibles.`), { status: 409, code: 'INSUFFICIENT_STOCK' });
      }
      const change = Math.abs(after - before);
      if (!change) throw Object.assign(new Error('El stock no cambió.'), { status: 400, code: 'NO_STOCK_CHANGE' });
      db.prepare('UPDATE products SET stock=?, updated_at=? WHERE id=? AND stock=?').run(after, new Date().toISOString(), productId, before);
      const now = new Date().toISOString();
      const movementResult = db.prepare(`INSERT INTO inventory_movements
        (product_id, type, quantity, stock_before, stock_after, created_at, cashier_uid, cashier_name, reason, is_demo, request_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`)
        .run(productId, type, change, before, after, now, req.user.uid, req.user.name, reason.trim(), requestId ?? null);
      const movement = db.prepare(`SELECT m.*, p.name AS product_name FROM inventory_movements m
        JOIN products p ON p.id=m.product_id WHERE m.id=?`).get(movementResult.lastInsertRowid);
      return { duplicate: false, movement: movementJson(movement), product: productJson(db.prepare('SELECT * FROM products WHERE id=?').get(productId)) };
    });
    res.status(result.duplicate ? 200 : 201).json({ ok: true, data: result });
  }, true));

  app.post('/api/charges', ...privateRoute((req, res) => {
    const key = req.get('idempotency-key');
    if (!key || key.length < 16 || key.length > 128) {
      return respondError(res, 400, 'INVALID_IDEMPOTENCY_KEY', 'Envía una clave de idempotencia de 16 a 128 caracteres.');
    }
    const checked = validateCharge(req.body);
    if (checked.error) return respondError(res, 400, 'INVALID_REQUEST', checked.error);
    const fingerprint = crypto.createHash('sha256').update(JSON.stringify(req.body)).digest('hex');
    const existing = db.prepare('SELECT fingerprint, response_json FROM idempotency_keys WHERE cashier_uid=? AND key=?').get(req.user.uid, key);
    if (existing) {
      if (existing.fingerprint !== fingerprint) return respondError(res, 409, 'IDEMPOTENCY_CONFLICT', 'La clave ya se usó para una solicitud distinta.');
      return res.status(200).json({ ...JSON.parse(existing.response_json), duplicate: true });
    }

    const itemsById = new Map();
    for (const item of req.body.items) {
      const current = itemsById.get(item.productId);
      if (current) current.quantity += item.quantity;
      else itemsById.set(item.productId, { ...item });
    }
    const products = [];
    let serverTotal = 0;
    for (const item of itemsById.values()) {
      const product = db.prepare('SELECT * FROM products WHERE id=? AND active=1').get(item.productId);
      if (!product) return respondError(res, 409, 'PRODUCT_UNAVAILABLE', `El producto ${item.productId} no está disponible en el catálogo central. Sincroniza el catálogo.`, { productId: item.productId });
      if (item.unitPriceCents !== product.price_cents) return respondError(res, 409, 'PRICE_CHANGED', `El precio central de ${product.name} cambió. Actualiza el carrito.`, { productId: item.productId, authoritativePriceCents: product.price_cents });
      if (product.stock < item.quantity) return respondError(res, 409, 'INSUFFICIENT_STOCK', `Stock insuficiente para ${product.name}: quedan ${product.stock} y se solicitan ${item.quantity}.`, { productId: item.productId, available: product.stock, requested: item.quantity });
      serverTotal += product.price_cents * item.quantity;
      products.push({ product, quantity: item.quantity });
    }
    if (serverTotal !== checked.totalCents) return respondError(res, 409, 'PRICE_CHANGED', 'El importe local no coincide con los precios del catálogo central. Actualiza el carrito.');
    if (req.body.method === 'cash' && req.body.amountReceivedCents < serverTotal) return respondError(res, 400, 'INVALID_AMOUNT', 'El efectivo recibido no cubre el total central.');

    const now = new Date().toISOString();
    const approved = req.body.method === 'cash' || random() < approvalRate;
    // Reuse the client idempotency key as the sale ID. If the response is lost,
    // an offline sync of that same checkout can recognize the committed sale.
    const operationId = key;
    const status = approved ? 'approved' : 'rejected';
    const received = req.body.method === 'cash' ? req.body.amountReceivedCents : serverTotal;
    const change = req.body.method === 'cash' ? received - serverTotal : 0;
    const response = {
      ok: true,
      data: {
        operationId, status, method: req.body.method, totalCents: serverTotal,
        amountReceivedCents: received, changeCents: change,
        cashierUid: req.user.uid, cashierName: req.user.name, createdAt: now,
        deviceId: req.body.deviceId ?? null,
        simulated: req.body.method !== 'cash', centralized: true,
        stockUpdates: approved ? products.map(({ product, quantity }) => ({
          productId: product.id,
          stock: product.stock - quantity,
        })) : [],
      },
      duplicate: false,
    };
    const committed = inTransaction(db, () => {
      const concurrent = db.prepare('SELECT fingerprint, response_json FROM idempotency_keys WHERE cashier_uid=? AND key=?').get(req.user.uid, key);
      if (concurrent) {
        if (concurrent.fingerprint !== fingerprint) throw Object.assign(new Error('La clave ya se usó para una solicitud distinta.'), { status: 409, code: 'IDEMPOTENCY_CONFLICT' });
        return { ...JSON.parse(concurrent.response_json), duplicate: true };
      }
      db.prepare(`INSERT INTO payment_attempts(operation_id, cashier_uid, method, status, amount_cents, created_at)
        VALUES (?, ?, ?, ?, ?, ?)`).run(operationId, req.user.uid, req.body.method, status, serverTotal, now);
      if (approved) {
        db.prepare(`INSERT INTO sales(id, payment_operation_id, cashier_uid, cashier_name, created_at,
          subtotal_cents, total_cents, method, status, device_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'approved', ?)`)
          .run(operationId, operationId, req.user.uid, req.user.name, now, serverTotal,
            serverTotal, req.body.method, req.body.deviceId ?? null);
        const insertDetail = db.prepare(`INSERT INTO sale_details
          (sale_id, product_id, product_name, brand, presentation, category, quantity, unit_price_cents, subtotal_cents)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`);
        const insertMovement = db.prepare(`INSERT INTO inventory_movements
          (product_id, type, quantity, stock_before, stock_after, created_at, cashier_uid, cashier_name, reason, is_demo)
          VALUES (?, 'sale_exit', ?, ?, ?, ?, ?, ?, ?, 0)`);
        for (const { product, quantity } of products) {
          const lineSubtotal = product.price_cents * quantity;
          insertDetail.run(operationId, product.id, product.name, product.brand, product.presentation,
            product.category, quantity, product.price_cents, lineSubtotal);
          const newStock = product.stock - quantity;
          const update = db.prepare('UPDATE products SET stock=?, updated_at=? WHERE id=? AND active=1 AND stock>=?')
            .run(newStock, now, product.id, quantity);
          if (update.changes !== 1) throw Object.assign(new Error(`Stock insuficiente para ${product.name}.`), { status: 409, code: 'INSUFFICIENT_STOCK' });
          insertMovement.run(product.id, quantity, product.stock, newStock, now, req.user.uid, req.user.name, `Venta ${operationId}`);
        }
        db.prepare(`INSERT INTO payments(id, sale_id, operation_id, method, received_cents,
          change_cents, status, created_at, simulated) VALUES (?, ?, ?, ?, ?, ?, 'approved', ?, ?)`)
          .run(operationId, operationId, operationId, req.body.method, received, change, now, req.body.method === 'cash' ? 0 : 1);
      }
      db.prepare('INSERT INTO idempotency_keys(cashier_uid, key, fingerprint, response_json, created_at) VALUES (?, ?, ?, ?, ?)')
        .run(req.user.uid, key, fingerprint, JSON.stringify(response), now);
      return response;
    });
    res.status(200).json(committed);
  }));

  app.post('/api/sales/sync-offline', ...privateRoute((req, res) => {
    const { deviceId, sales } = req.body ?? {};
    if (!isText(deviceId, 128) || !Array.isArray(sales) || sales.length < 1 || sales.length > 50) {
      return respondError(res, 400, 'INVALID_OFFLINE_SALES', 'Envía un dispositivo y entre 1 y 50 ventas pendientes.');
    }
    const normalized = [];
    for (const sale of sales) {
      if (!sale || typeof sale !== 'object' || Array.isArray(sale)) {
        return respondError(res, 400, 'INVALID_OFFLINE_SALE', 'Una venta pendiente tiene datos inválidos.');
      }
      const candidate = {
        ...sale,
        cashierUid: req.user.uid,
        cashierName: req.user.name,
      };
      if (!Array.isArray(sale.details) || sale.details.length > 200 ||
          sale.details.some((detail) => !detail || typeof detail !== 'object') ||
          !validSaleImport(candidate) || sale.id !== sale.operationId ||
          sale.details.some((detail) => detail.brand !== undefined && typeof detail.brand !== 'string' ||
            detail.presentation !== undefined && typeof detail.presentation !== 'string' ||
            detail.category !== undefined && typeof detail.category !== 'string' ||
            detail.subtotalCents !== detail.quantity * detail.unitPriceCents)) {
        return respondError(res, 400, 'INVALID_OFFLINE_SALE', 'Una venta pendiente tiene datos inválidos.');
      }
      normalized.push(candidate);
    }

    const result = inTransaction(db, () => {
      const receipts = [];
      const allConflicts = [];
      for (const sale of normalized) {
        const fingerprint = crypto.createHash('sha256')
          .update(JSON.stringify({ sale, deviceId }))
          .digest('hex');
        const prior = db.prepare('SELECT fingerprint FROM offline_sale_syncs WHERE sale_id=?').get(sale.id);
        if (prior) {
          if (prior.fingerprint !== fingerprint) {
            throw Object.assign(new Error('El identificador de venta ya se usó con otros datos.'), { status: 409, code: 'OFFLINE_SALE_CONFLICT' });
          }
          const conflicts = db.prepare('SELECT * FROM inventory_conflicts WHERE sale_id=? AND resolved_at IS NULL ORDER BY id').all(sale.id).map(conflictJson);
          receipts.push({ saleId: sale.id, duplicate: true, conflicts });
          allConflicts.push(...conflicts);
          continue;
        }

        // A timed-out charge may already have been committed by this cashier.
        // Match the persistent key before importing the local fallback copy.
        const priorCharge = db.prepare('SELECT response_json FROM idempotency_keys WHERE cashier_uid=? AND key=?')
          .get(req.user.uid, sale.operationId);
        if (priorCharge) {
          const charge = JSON.parse(priorCharge.response_json);
          if (charge.data?.status === 'approved') {
            db.prepare('INSERT INTO offline_sale_syncs(sale_id,device_id,fingerprint,synced_at) VALUES(?,?,?,?)')
              .run(sale.id, deviceId, fingerprint, new Date().toISOString());
            receipts.push({ saleId: sale.id, duplicate: true, conflicts: [] });
            continue;
          }
        }

        const existingSale = db.prepare('SELECT id FROM sales WHERE id=? OR payment_operation_id=?').get(sale.id, sale.operationId);
        if (existingSale) {
          db.prepare('INSERT INTO offline_sale_syncs(sale_id,device_id,fingerprint,synced_at) VALUES(?,?,?,?)')
            .run(sale.id, deviceId, fingerprint, new Date().toISOString());
          receipts.push({ saleId: sale.id, duplicate: true, conflicts: [] });
          continue;
        }

        db.prepare(`INSERT INTO sales(id,payment_operation_id,cashier_uid,cashier_name,created_at,
          subtotal_cents,total_cents,method,status,device_id) VALUES(?,?,?,?,?,?,?,?,'approved',?)`)
          .run(sale.id, sale.operationId, req.user.uid, req.user.name, sale.createdAt,
            sale.subtotalCents, sale.totalCents, sale.method, deviceId);
        const insertDetail = db.prepare(`INSERT INTO sale_details
          (sale_id,product_id,product_name,brand,presentation,category,quantity,unit_price_cents,subtotal_cents)
          VALUES(?,?,?,?,?,?,?,?,?)`);
        for (const detail of sale.details) {
          insertDetail.run(sale.id, detail.productId, detail.name, detail.brand ?? '',
            detail.presentation ?? '', detail.category ?? '', detail.quantity,
            detail.unitPriceCents, detail.subtotalCents);
        }
        db.prepare(`INSERT INTO payments(id,sale_id,operation_id,method,received_cents,change_cents,status,created_at,simulated)
          VALUES(?,?,?,?,?,?, 'approved', ?, 1)`)
          .run(`offline-${sale.operationId}`, sale.id, sale.operationId, sale.method,
            sale.receivedCents, sale.changeCents, sale.createdAt);

        const quantities = new Map();
        for (const detail of sale.details) {
          const current = quantities.get(detail.productId) ?? { quantity: 0, name: detail.name };
          current.quantity += detail.quantity;
          quantities.set(detail.productId, current);
        }
        const saleConflicts = [];
        for (const [productId, requested] of quantities) {
          const product = db.prepare('SELECT * FROM products WHERE id=?').get(productId);
          const available = product?.stock ?? 0;
          const productName = product?.name ?? requested.name;
          const consumed = Math.min(available, requested.quantity);
          const after = available - consumed;
          if (consumed > 0) {
            db.prepare('UPDATE products SET stock=?,updated_at=? WHERE id=?')
              .run(after, new Date().toISOString(), productId);
            db.prepare(`INSERT INTO inventory_movements
              (product_id,type,quantity,stock_before,stock_after,created_at,cashier_uid,cashier_name,reason,is_demo)
              VALUES(?,'sale_exit',?,?,?,?,?,?,?,0)`)
              .run(productId, consumed, available, after, sale.createdAt, req.user.uid,
                req.user.name, `Venta offline ${sale.id}`);
          }
          if (requested.quantity > available) {
            const conflict = db.prepare(`INSERT INTO inventory_conflicts
              (sale_id,product_id,product_name,requested_quantity,available_stock,shortage_quantity,
               cashier_uid,cashier_name,device_id,created_at)
              VALUES(?,?,?,?,?,?,?,?,?,?)`).run(sale.id, productId, productName,
                requested.quantity, available, requested.quantity - available,
                req.user.uid, req.user.name, deviceId, sale.createdAt);
            const row = db.prepare('SELECT * FROM inventory_conflicts WHERE id=?').get(conflict.lastInsertRowid);
            saleConflicts.push(conflictJson(row));
            allConflicts.push(conflictJson(row));
          }
        }
        db.prepare('INSERT INTO offline_sale_syncs(sale_id,device_id,fingerprint,synced_at) VALUES(?,?,?,?)')
          .run(sale.id, deviceId, fingerprint, new Date().toISOString());
        receipts.push({ saleId: sale.id, duplicate: false, conflicts: saleConflicts });
      }
      return { receipts, conflicts: allConflicts };
    });
    res.json({ ok: true, data: result });
  }));

  app.get('/api/sales', ...privateRoute((req, res) => {
    const where = ["status='approved'"];
    const args = [];
    if (req.query.from) { where.push('created_at>=?'); args.push(req.query.from); }
    if (req.query.to) { where.push('created_at<?'); args.push(req.query.to); }
    if (req.query.cashierUid && admins.has(req.user.uid)) { where.push('cashier_uid=?'); args.push(req.query.cashierUid); }
    const limit = Math.min(Math.max(Number.parseInt(req.query.limit ?? '200', 10) || 200, 1), 1000);
    const rows = db.prepare(`SELECT * FROM sales WHERE ${where.join(' AND ')} ORDER BY created_at DESC LIMIT ?`).all(...args, limit);
    res.json({ ok: true, data: rows.map((row) => saleJson(db, row, req.query.details !== 'false')) });
  }));
  app.get('/api/sales/:id', ...privateRoute((req, res, next) => {
    if (req.params.id === 'summary') return next('route');
    const row = db.prepare('SELECT * FROM sales WHERE id=?').get(req.params.id);
    if (!row) return respondError(res, 404, 'SALE_NOT_FOUND', 'Venta no encontrada.');
    res.json({ ok: true, data: saleJson(db, row) });
  }));
  app.get('/api/sales/summary', ...privateRoute((req, res) => {
    const dateFilter = [];
    const args = [];
    if (req.query.from) { dateFilter.push('created_at>=?'); args.push(req.query.from); }
    if (req.query.to) { dateFilter.push('created_at<?'); args.push(req.query.to); }
    const where = `status='approved'${dateFilter.length ? ` AND ${dateFilter.join(' AND ')}` : ''}`;
    const totals = db.prepare(`SELECT COALESCE(SUM(total_cents),0) AS total_cents, COUNT(*) AS sales_count FROM sales WHERE ${where}`).get(...args);
    const salesJoinWhere = where.replaceAll('created_at', 's.created_at').replaceAll('status=', 's.status=');
    const units = db.prepare(`SELECT COALESCE(SUM(d.quantity),0) AS units FROM sale_details d JOIN sales s ON s.id=d.sale_id WHERE ${salesJoinWhere}`).get(...args);
    const byMethod = db.prepare(`SELECT method AS label, COUNT(*) AS count, SUM(total_cents) AS total_cents FROM sales WHERE ${where} GROUP BY method ORDER BY total_cents DESC`).all(...args);
    const byCashier = db.prepare(`SELECT cashier_uid AS uid, cashier_name AS name, COUNT(*) AS count, SUM(total_cents) AS total_cents FROM sales WHERE ${where} GROUP BY cashier_uid,cashier_name ORDER BY total_cents DESC`).all(...args);
    const topProducts = db.prepare(`SELECT d.product_id AS productId, d.product_name AS name,
      SUM(d.quantity) AS units, SUM(d.subtotal_cents) AS total_cents
      FROM sale_details d JOIN sales s ON s.id=d.sale_id WHERE ${salesJoinWhere}
      GROUP BY d.product_id,d.product_name ORDER BY units DESC,total_cents DESC LIMIT 10`).all(...args);
    const byCategory = db.prepare(`SELECT d.category AS label,SUM(d.quantity) AS units,
      SUM(d.subtotal_cents) AS total_cents FROM sale_details d JOIN sales s ON s.id=d.sale_id
      WHERE ${salesJoinWhere} GROUP BY d.category ORDER BY units DESC`).all(...args);
    const daily = db.prepare(`SELECT substr(created_at,1,10) AS date, COUNT(*) AS count, SUM(total_cents) AS total_cents FROM sales WHERE ${where} GROUP BY date ORDER BY date`).all(...args);
    const lowStock = db.prepare(`SELECT * FROM products WHERE active=1 AND (stock=0 OR (minimum_stock>0 AND stock<=minimum_stock)) ORDER BY stock,name COLLATE NOCASE`).all();
    const movementFilter = dateFilter.map((part) => part.replaceAll('created_at', 'm.created_at')).join(' AND ');
    const movements = db.prepare(`SELECT m.product_id AS productId,p.name,COUNT(*) AS count,SUM(m.quantity) AS units FROM inventory_movements m JOIN products p ON p.id=m.product_id WHERE m.is_demo=0 ${movementFilter ? `AND ${movementFilter}` : ''} GROUP BY m.product_id,p.name ORDER BY count DESC,units DESC LIMIT 10`).all(...args);
    res.json({ ok: true, data: {
      totalCents: totals.total_cents,
      salesCount: totals.sales_count,
      averageCents: totals.sales_count ? Math.floor(totals.total_cents / totals.sales_count) : 0,
      units: units.units,
      byMethod,
      byCashier,
      topProducts,
      byCategory,
      daily,
      lowStock: lowStock.map(productJson),
      inventoryMovements: movements,
    } });
  }));

  app.post('/api/sales/import-local', ...privateRoute((req, res) => {
    if (!Array.isArray(req.body?.sales) || req.body.sales.length > 1000) return respondError(res, 400, 'INVALID_SALES', 'sales debe ser una lista de hasta 1000 ventas.');
    const result = inTransaction(db, () => {
      let imported = 0;
      for (const sale of req.body.sales) {
        if (!validSaleImport(sale)) throw Object.assign(new Error('Hay una venta histórica local inválida.'), { status: 400, code: 'INVALID_SALE' });
        if (db.prepare('SELECT id FROM sales WHERE id=? OR payment_operation_id=?').get(sale.id, sale.operationId)) continue;
        db.prepare(`INSERT INTO sales(id,payment_operation_id,cashier_uid,cashier_name,created_at,subtotal_cents,total_cents,method,status,imported_local)
          VALUES(?,?,?,?,?,?,?,?, 'approved',1)`).run(sale.id,sale.operationId,sale.cashierUid,sale.cashierName,sale.createdAt,sale.subtotalCents,sale.totalCents,sale.method);
        const details = db.prepare(`INSERT INTO sale_details(sale_id,product_id,product_name,brand,presentation,category,quantity,unit_price_cents,subtotal_cents)
          VALUES(?,?,?,?,?,?,?,?,?)`);
        for (const d of sale.details) details.run(sale.id,d.productId,d.name,d.brand ?? '',d.presentation ?? '',d.category ?? '',d.quantity,d.unitPriceCents,d.subtotalCents);
        db.prepare(`INSERT INTO payments(id,sale_id,operation_id,method,received_cents,change_cents,status,created_at,simulated)
          VALUES(?,?,?,?,?,?, 'approved', ?, ?)`)
          .run(`import-${sale.operationId}`,sale.id,sale.operationId,sale.method,sale.receivedCents,sale.changeCents,sale.createdAt,sale.method === 'cash' ? 0 : 1);
        imported++;
      }
      return { imported, skipped: req.body.sales.length - imported };
    });
    res.json({ ok: true, data: result });
  }, true));

  app.use((error, _req, res, _next) => {
    if (error instanceof SyntaxError && 'body' in error) return respondError(res, 400, 'INVALID_JSON', 'El cuerpo JSON no es válido.');
    if (error.status) return respondError(res, error.status, error.code || 'REQUEST_FAILED', error.message);
    console.error('Error de la API:', error);
    return respondError(res, 500, 'INTERNAL_ERROR', 'No se pudo procesar la solicitud.');
  });
  return app;
}

function validProduct(p) {
  return p && isText(p.id, 100) && isText(p.name, 200) && isText(p.category, 100) &&
    integer(p.priceCents, 0, 100000000) && (p.brand === undefined || typeof p.brand === 'string') &&
    (p.brand?.length ?? 0) <= 200 &&
    (p.presentation === undefined || (typeof p.presentation === 'string' && p.presentation.length <= 200)) &&
    (p.barcode === undefined || p.barcode === null || (typeof p.barcode === 'string' && p.barcode.length <= 100)) &&
    (p.imagePath === undefined || p.imagePath === null || (typeof p.imagePath === 'string' && p.imagePath.length <= 2048)) &&
    (p.minimumStock === undefined || integer(p.minimumStock, 0, 10000000));
}

function movementJson(row) {
  return {
    id: row.id,
    productId: row.product_id,
    productName: row.product_name,
    type: row.type,
    quantity: row.quantity,
    stockBefore: row.stock_before,
    stockAfter: row.stock_after,
    createdAt: row.created_at,
    cashierUid: row.cashier_uid,
    cashierName: row.cashier_name,
    reason: row.reason,
    demo: row.is_demo === 1,
  };
}

function conflictJson(row) {
  return {
    id: row.id,
    saleId: row.sale_id,
    productId: row.product_id,
    productName: row.product_name,
    requestedQuantity: row.requested_quantity,
    availableStock: row.available_stock,
    shortageQuantity: row.shortage_quantity,
    cashierUid: row.cashier_uid,
    cashierName: row.cashier_name,
    deviceId: row.device_id,
    createdAt: row.created_at,
    resolvedAt: row.resolved_at,
    resolved: row.resolved_at !== null,
  };
}

function validSaleImport(sale) {
  if (!(sale && isText(sale.id) && isText(sale.operationId) && isText(sale.cashierUid) &&
    isText(sale.cashierName) && typeof sale.createdAt === 'string' && Number.isFinite(Date.parse(sale.createdAt)) &&
    integer(sale.subtotalCents) && integer(sale.totalCents) && ['cash','card','qr'].includes(sale.method) &&
    integer(sale.receivedCents) && integer(sale.changeCents) && Array.isArray(sale.details) && sale.details.length > 0 &&
    sale.details.every((d) => d && typeof d === 'object' && !Array.isArray(d) && isText(d.productId) && isText(d.name) && integer(d.quantity,1) && integer(d.unitPriceCents) && integer(d.subtotalCents)))) return false;
  const detailsTotal = sale.details.reduce((sum, detail) => sum + detail.quantity * detail.unitPriceCents, 0);
  if (!Number.isSafeInteger(detailsTotal) || detailsTotal !== sale.totalCents || sale.subtotalCents !== sale.totalCents) return false;
  if (sale.method === 'cash') return sale.receivedCents >= sale.totalCents && sale.changeCents === sale.receivedCents - sale.totalCents;
  return sale.receivedCents === sale.totalCents && sale.changeCents === 0;
}

function importLegacyIdempotency(db, file) {
  const fs = require('node:fs');
  try {
    const entries = JSON.parse(fs.readFileSync(path.resolve(file), 'utf8'));
    const insert = db.prepare(`INSERT OR IGNORE INTO idempotency_keys(cashier_uid,key,fingerprint,response_json,created_at)
      VALUES(?,?,?,?,?)`);
    inTransaction(db, () => {
      for (const [combined, value] of Object.entries(entries)) {
        const separator = combined.indexOf(':');
        if (separator < 1 || !value?.fingerprint || !value?.response) continue;
        insert.run(combined.slice(0, separator), combined.slice(separator + 1), value.fingerprint,
          JSON.stringify(value.response), value.response.data?.createdAt || new Date().toISOString());
      }
    });
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
}

module.exports = { createApp, validateCharge };
