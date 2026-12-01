// One-time migration: node tools/import_sqlite_to_firestore.js <sqlite-path> [--dry-run]
const fs = require('node:fs');
const { DatabaseSync } = require('node:sqlite');
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');

const file = process.argv[2];
if (!file) throw new Error('Uso: node tools/import_sqlite_to_firestore.js <ruta-sqlite> [--dry-run]');
const projectId = process.env.GOOGLE_CLOUD_PROJECT;
const credentialsPath = process.env.GOOGLE_APPLICATION_CREDENTIALS;
if (!projectId || !credentialsPath || !fs.existsSync(credentialsPath)) throw new Error('Configura GOOGLE_CLOUD_PROJECT y GOOGLE_APPLICATION_CREDENTIALS.');
const dryRun = process.argv.includes('--dry-run');
initializeApp({ credential: cert(JSON.parse(fs.readFileSync(credentialsPath, 'utf8'))), projectId });
const firestore = getFirestore();
const sqlite = new DatabaseSync(file, { readOnly: true });
const safeAll = (sql) => { try { return sqlite.prepare(sql).all(); } catch (e) { if (/no such table/i.test(e.message)) return []; throw e; } };
const iso = (v) => Timestamp.fromDate(new Date(v || Date.now()));
async function main() {
  const marker = firestore.collection('settings').doc('sqliteMigrationV1');
  if ((await marker.get()).exists) throw new Error('La importación ya se marcó como completada; no se sobrescribirán datos.');
  const products = safeAll('SELECT * FROM products');
  const movements = safeAll('SELECT * FROM inventory_movements');
  const sales = safeAll('SELECT * FROM sales');
  const details = safeAll('SELECT * FROM sale_details');
  const payments = safeAll('SELECT * FROM payments');
  const conflicts = safeAll('SELECT * FROM inventory_conflicts');
  const settings = safeAll('SELECT * FROM settings');
  const groups = new Map();
  for (const d of details) { const a = groups.get(d.sale_id) || []; a.push({ productId:d.product_id, name:d.product_name, brand:d.brand || '', presentation:d.presentation || '', category:d.category || '', quantity:d.quantity, unitPriceCents:d.unit_price_cents, subtotalCents:d.subtotal_cents }); groups.set(d.sale_id,a); }
  if (dryRun) { console.log(JSON.stringify({ dryRun:true, products:products.length, movements:movements.length, sales:sales.length })); return; }
  let batch = firestore.batch(), count = 0;
  const commit = async () => { if (count) await batch.commit(); batch = firestore.batch(); count = 0; };
  const put = async (ref, data) => { if (count >= 450) await commit(); batch.set(ref, data, { merge:true }); count++; };
  for (const p of products) await put(firestore.collection('products').doc(p.id), { id:p.id, name:p.name, brand:p.brand || '', presentation:p.presentation || '', category:p.category, priceCents:p.price_cents, barcode:p.barcode || null, imagePath:p.image_path || null, active:!!p.active, stock:p.stock, minimumStock:p.minimum_stock, demo:!!p.is_demo, updatedAt:iso(p.updated_at) });
  for (const m of movements) await put(firestore.collection('movements').doc(`sqlite_${m.id}`), { productId:m.product_id, type:m.type, quantity:m.quantity, stockBefore:m.stock_before, stockAfter:m.stock_after, createdAt:iso(m.created_at), cashierUid:m.cashier_uid, cashierName:m.cashier_name, reason:m.reason || '', demo:!!m.is_demo });
  for (const s of sales) {
    const p = payments.find((x) => x.sale_id === s.id);
    await put(firestore.collection('sales').doc(s.id), { paymentOperationId:s.payment_operation_id || s.id, cashierUid:s.cashier_uid, cashierName:s.cashier_name || s.cashier_uid, createdAt:iso(s.created_at), subtotalCents:s.subtotal_cents, totalCents:s.total_cents, method:s.method, status:s.status, deviceId:s.device_id || '', importedLocal:!!s.imported_local,
      details:groups.get(s.id) || [], payment:{ receivedCents:p?.received_cents || s.total_cents, changeCents:p?.change_cents || 0, status:p?.status || s.status, simulated:!!p?.simulated } });
  }
  for (const c of conflicts) await put(firestore.collection('inventoryConflicts').doc(`sqlite_${c.id}`), {
    saleId:c.sale_id, productId:c.product_id, productName:c.product_name, requestedQuantity:c.requested_quantity,
    availableStock:c.available_stock, shortageQuantity:c.shortage_quantity, cashierUid:c.cashier_uid,
    cashierName:c.cashier_name, deviceId:c.device_id, createdAt:iso(c.created_at),
    resolvedAt:c.resolved_at ? iso(c.resolved_at) : null,
  });
  await commit();
  await marker.create({ completedAt:Timestamp.now(), source:file, productCount:products.length, movementCount:movements.length, saleCount:sales.length, legacyDemoInventoryInitialized:settings.some((s) => s.key === 'demo_inventory_v1') });
  console.log(`Importación completada: ${products.length} productos, ${movements.length} movimientos y ${sales.length} ventas.`);
}
main().finally(() => { sqlite.close(); }).catch((e) => { console.error(e.message); process.exitCode = 1; });
