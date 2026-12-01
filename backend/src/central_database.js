const fs = require('node:fs');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');
const demoCatalog = require('./demo_catalog.json');

function openCentralDatabase(file = './data/minimarket.sqlite') {
  const target = file === ':memory:' ? file : path.resolve(file);
  if (target !== ':memory:') fs.mkdirSync(path.dirname(target), { recursive: true });
  const db = new DatabaseSync(target);
  db.exec('PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000;');
  if (target !== ':memory:') db.exec('PRAGMA journal_mode = WAL;');
  db.exec(`
    CREATE TABLE IF NOT EXISTS products (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      brand TEXT NOT NULL DEFAULT '',
      presentation TEXT NOT NULL DEFAULT '',
      category TEXT NOT NULL,
      price_cents INTEGER NOT NULL CHECK (price_cents >= 0),
      barcode TEXT,
      image_path TEXT,
      active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0, 1)),
      stock INTEGER NOT NULL DEFAULT 0 CHECK (stock >= 0),
      minimum_stock INTEGER NOT NULL DEFAULT 0 CHECK (minimum_stock >= 0),
      is_demo INTEGER NOT NULL DEFAULT 0 CHECK (is_demo IN (0, 1)),
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS inventory_movements (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id TEXT NOT NULL REFERENCES products(id),
      type TEXT NOT NULL CHECK (type IN ('entry', 'manual_exit', 'adjustment', 'sale_exit')),
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      stock_before INTEGER NOT NULL CHECK (stock_before >= 0),
      stock_after INTEGER NOT NULL CHECK (stock_after >= 0),
      created_at TEXT NOT NULL,
      cashier_uid TEXT NOT NULL,
      cashier_name TEXT NOT NULL,
      reason TEXT NOT NULL DEFAULT '',
      is_demo INTEGER NOT NULL DEFAULT 0 CHECK (is_demo IN (0, 1)),
      request_id TEXT UNIQUE
    );
    CREATE INDEX IF NOT EXISTS idx_inventory_product_date
      ON inventory_movements(product_id, created_at DESC);
    CREATE TABLE IF NOT EXISTS sales (
      id TEXT PRIMARY KEY,
      payment_operation_id TEXT NOT NULL UNIQUE,
      cashier_uid TEXT NOT NULL,
      cashier_name TEXT NOT NULL,
      created_at TEXT NOT NULL,
      subtotal_cents INTEGER NOT NULL CHECK (subtotal_cents >= 0),
      total_cents INTEGER NOT NULL CHECK (total_cents >= 0),
      method TEXT NOT NULL CHECK (method IN ('cash', 'card', 'qr')),
      status TEXT NOT NULL CHECK (status = 'approved'),
      imported_local INTEGER NOT NULL DEFAULT 0 CHECK (imported_local IN (0, 1)),
      device_id TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_sales_date ON sales(created_at DESC);
    CREATE INDEX IF NOT EXISTS idx_sales_cashier_date ON sales(cashier_uid, created_at DESC);
    CREATE TABLE IF NOT EXISTS sale_details (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id TEXT NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
      product_id TEXT NOT NULL,
      product_name TEXT NOT NULL,
      brand TEXT NOT NULL DEFAULT '',
      presentation TEXT NOT NULL DEFAULT '',
      category TEXT NOT NULL DEFAULT '',
      quantity INTEGER NOT NULL CHECK (quantity > 0),
      unit_price_cents INTEGER NOT NULL CHECK (unit_price_cents >= 0),
      subtotal_cents INTEGER NOT NULL CHECK (subtotal_cents >= 0)
    );
    CREATE TABLE IF NOT EXISTS payments (
      id TEXT PRIMARY KEY,
      sale_id TEXT NOT NULL UNIQUE REFERENCES sales(id) ON DELETE CASCADE,
      operation_id TEXT NOT NULL UNIQUE,
      method TEXT NOT NULL CHECK (method IN ('cash', 'card', 'qr')),
      received_cents INTEGER NOT NULL CHECK (received_cents >= 0),
      change_cents INTEGER NOT NULL CHECK (change_cents >= 0),
      status TEXT NOT NULL CHECK (status = 'approved'),
      created_at TEXT NOT NULL,
      simulated INTEGER NOT NULL CHECK (simulated IN (0, 1))
    );
    CREATE TABLE IF NOT EXISTS payment_attempts (
      operation_id TEXT PRIMARY KEY,
      cashier_uid TEXT NOT NULL,
      method TEXT NOT NULL,
      status TEXT NOT NULL CHECK (status IN ('approved', 'rejected')),
      amount_cents INTEGER NOT NULL,
      created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS idempotency_keys (
      cashier_uid TEXT NOT NULL,
      key TEXT NOT NULL,
      fingerprint TEXT NOT NULL,
      response_json TEXT NOT NULL,
      created_at TEXT NOT NULL,
      PRIMARY KEY (cashier_uid, key)
    );
    CREATE TABLE IF NOT EXISTS settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS offline_sale_syncs (
      sale_id TEXT PRIMARY KEY,
      device_id TEXT NOT NULL,
      fingerprint TEXT NOT NULL,
      synced_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS inventory_conflicts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id TEXT NOT NULL,
      product_id TEXT NOT NULL,
      product_name TEXT NOT NULL,
      requested_quantity INTEGER NOT NULL CHECK (requested_quantity > 0),
      available_stock INTEGER NOT NULL CHECK (available_stock >= 0),
      shortage_quantity INTEGER NOT NULL CHECK (shortage_quantity > 0),
      cashier_uid TEXT NOT NULL,
      cashier_name TEXT NOT NULL,
      device_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      resolved_at TEXT
    );
    CREATE INDEX IF NOT EXISTS idx_inventory_conflicts_unresolved
      ON inventory_conflicts(resolved_at, created_at DESC);
    PRAGMA user_version = 1;
  `);

  const saleColumns = new Set(db.prepare('PRAGMA table_info(sales)').all().map((row) => row.name));
  if (!saleColumns.has('device_id')) db.exec('ALTER TABLE sales ADD COLUMN device_id TEXT');

  // Backfill only verified image metadata on an unchanged demo product.
  // Existing user supplied paths and all product/inventory fields are retained.
  const updateDemoImage = db.prepare(`
    UPDATE products SET image_path = ?
    WHERE id = ? AND name = ? AND brand = ? AND presentation = ?
      AND category = ? AND is_demo = 1 AND (image_path IS NULL OR image_path = '')
  `);
  for (const product of demoCatalog) {
    if (product.imagePath) {
      updateDemoImage.run(
        product.imagePath, product.id, product.name, product.brand,
        product.presentation, product.category,
      );
    }
  }

  return db;
}

function inTransaction(db, callback) {
  db.exec('BEGIN IMMEDIATE');
  try {
    const result = callback();
    db.exec('COMMIT');
    return result;
  } catch (error) {
    db.exec('ROLLBACK');
    throw error;
  }
}

function initializeDemoInventory(db) {
  const now = new Date().toISOString();
  return inTransaction(db, () => {
    const initialized = db.prepare(
      "SELECT value FROM settings WHERE key = 'demo_inventory_v1'",
    ).get();
    if (initialized) {
      return {
        alreadyInitialized: true,
        productsAdded: 0,
        stockInitialized: 0,
        movementsCreated: 0,
        productsPreserved: demoCatalog.length,
      };
    }

    const selectProduct = db.prepare('SELECT * FROM products WHERE id = ?');
    const movementCount = db.prepare(
      'SELECT COUNT(*) AS count FROM inventory_movements WHERE product_id = ?',
    );
    const insertProduct = db.prepare(`
      INSERT OR IGNORE INTO products
        (id, name, brand, presentation, category, price_cents, barcode, image_path,
         active, stock, minimum_stock, is_demo, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, 1, ?)
    `);
    const initializeExisting = db.prepare(`
      UPDATE products
      SET stock = ?, minimum_stock = CASE WHEN minimum_stock = 0 THEN ? ELSE minimum_stock END,
          is_demo = 1, updated_at = ?
      WHERE id = ? AND stock = 0
    `);
    const movement = db.prepare(`
      INSERT INTO inventory_movements
        (product_id, type, quantity, stock_before, stock_after, created_at,
         cashier_uid, cashier_name, reason, is_demo)
      VALUES (?, 'adjustment', ?, 0, ?, ?, 'demo-seed', 'Sistema',
              'Inicialización de stock ficticio de demostración v1', 1)
    `);

    let productsAdded = 0;
    let stockInitialized = 0;
    let movementsCreated = 0;
    let productsPreserved = 0;
    for (const product of demoCatalog) {
      const result = insertProduct.run(
        product.id, product.name, product.brand, product.presentation,
        product.category, product.priceCents, product.barcode, product.imagePath,
        product.stock, product.minimumStock, now,
      );
      if (result.changes === 1) {
        productsAdded++;
        stockInitialized++;
        if (product.stock > 0) {
          movement.run(product.id, product.stock, product.stock, now);
          movementsCreated++;
        }
        continue;
      }

      const existing = selectProduct.get(product.id);
      const hasMovements = movementCount.get(product.id).count > 0;
      const sameDemoProduct = existing &&
        existing.name === product.name &&
        existing.brand === product.brand &&
        existing.presentation === product.presentation &&
        existing.category === product.category &&
        existing.price_cents === product.priceCents;
      if (sameDemoProduct && existing.stock === 0 && !hasMovements) {
        const updated = initializeExisting.run(
          product.stock, product.minimumStock, now, product.id,
        );
        if (updated.changes === 1) {
          stockInitialized++;
          if (product.stock > 0) {
            movement.run(product.id, product.stock, product.stock, now);
            movementsCreated++;
          }
          continue;
        }
      }
      productsPreserved++;
    }
    db.prepare("INSERT INTO settings(key, value) VALUES ('demo_inventory_v1', ?)").run(now);
    return {
      alreadyInitialized: false,
      productsAdded,
      stockInitialized,
      movementsCreated,
      productsPreserved,
    };
  });
}

function productJson(row) {
  return {
    id: row.id,
    name: row.name,
    brand: row.brand,
    presentation: row.presentation,
    category: row.category,
    priceCents: row.price_cents,
    barcode: row.barcode,
    imagePath: row.image_path,
    active: row.active === 1,
    stock: row.stock,
    minimumStock: row.minimum_stock,
    demo: row.is_demo === 1,
    updatedAt: row.updated_at,
  };
}

function saleJson(db, row, includeDetails = true) {
  const sale = {
    id: row.id,
    operationId: row.payment_operation_id,
    cashierUid: row.cashier_uid,
    cashierName: row.cashier_name,
    createdAt: row.created_at,
    subtotalCents: row.subtotal_cents,
    totalCents: row.total_cents,
    method: row.method,
    status: row.status,
    importedLocal: row.imported_local === 1,
    deviceId: row.device_id ?? null,
  };
  if (includeDetails) {
    sale.details = db.prepare(`
      SELECT product_id AS productId, product_name AS name, brand,
             presentation, category, quantity, unit_price_cents AS unitPriceCents,
             subtotal_cents AS subtotalCents
      FROM sale_details WHERE sale_id = ? ORDER BY id
    `).all(row.id);
    sale.payment = db.prepare(`
      SELECT method, received_cents AS receivedCents, change_cents AS changeCents,
             status, created_at AS createdAt, simulated
      FROM payments WHERE sale_id = ?
    `).get(row.id) ?? null;
  }
  return sale;
}

module.exports = {
  openCentralDatabase,
  inTransaction,
  initializeDemoInventory,
  productJson,
  saleJson,
};
