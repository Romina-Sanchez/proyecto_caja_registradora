const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp, FieldValue } = require('firebase-admin/firestore');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { defineString, defineSecret } = require('firebase-functions/params');
const demoCatalog = require('./demo_catalog.json');
const { createGeminiRecognizer, validateRecognitionRequest } = require('./gemini_service');

initializeApp();
const db = getFirestore();
const adminsParam = defineString('ADMIN_UIDS', { default: '' });
const geminiKey = defineSecret('GEMINI_API_KEY');
const geminiModel = defineString('GEMINI_MODEL', { default: 'gemini-3.5-flash-lite' });
const admin = (uid) => adminsParam.value().split(',').map((s) => s.trim()).includes(uid);
const fail = (code, message) => { throw new HttpsError(code, message); };
const nowIso = () => new Date().toISOString();
const number = (v, label, min = 0) => {
  if (!Number.isInteger(v) || v < min) fail('invalid-argument', `${label} no es válido.`);
  return v;
};
const productJson = (d) => ({ id: d.id, ...d.data() });

async function processSale(sale, uid, name, deviceId, imported = false, online = false) {
  if (!sale || typeof sale.id !== 'string' || !sale.id || !Array.isArray(sale.details) || !sale.details.length) fail('invalid-argument', 'Venta inválida.');
  const details = sale.details.map((d) => ({
    productId: String(d.productId), name: String(d.name), brand: String(d.brand || ''),
    presentation: String(d.presentation || ''), category: String(d.category || ''),
    quantity: number(d.quantity, 'Cantidad', 1), unitPriceCents: number(d.unitPriceCents, 'Precio'),
    subtotalCents: number(d.subtotalCents, 'Subtotal'),
  }));
  const total = details.reduce((n, d) => n + d.subtotalCents, 0);
  if (!['cash', 'card', 'qr'].includes(sale.method)) fail('invalid-argument', 'Medio de pago inválido.');
  if (total !== number(sale.totalCents, 'Total') || details.some((d) => d.subtotalCents !== d.quantity * d.unitPriceCents)) fail('invalid-argument', 'Los importes de la venta no coinciden.');
  const fingerprint = JSON.stringify({ total, method: sale.method, details });
  const ref = db.collection('sales').doc(sale.id);
  return db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    if (existing.exists) {
      if (existing.data().fingerprint && existing.data().fingerprint !== fingerprint) fail('already-exists', 'El identificador de venta ya se usó con otros datos.');
      return { duplicate: true, sale: { id: ref.id, ...existing.data() }, conflicts: [] };
    }
    const productRefs = imported ? [] : [...new Set(details.map((d) => d.productId))].map((id) => db.collection('products').doc(id));
    const products = await Promise.all(productRefs.map((r) => tx.get(r)));
    const byId = new Map(products.map((p) => [p.id, p]));
    const conflicts = [];
    const stockChanges = new Map();
    const requested = new Map();
    for (const detail of (imported ? [] : details)) {
      const line = requested.get(detail.productId) || { name: detail.name, quantity: 0 };
      line.quantity += detail.quantity; requested.set(detail.productId, line);
    }
    for (const [productId, line] of requested) {
      const snap = byId.get(productId);
      if (!snap?.exists) {
        if (online) fail('not-found', 'Un producto del carrito ya no está en el catálogo.');
        conflicts.push({ productId, productName: line.name, requestedQuantity: line.quantity, availableStock: 0, shortageQuantity: line.quantity }); continue;
      }
      const available = Math.max(0, snap.data().stock || 0);
      if (online && details.some((d) => d.productId === productId && d.unitPriceCents !== snap.data().priceCents)) fail('failed-precondition', 'El precio de un producto cambió. Actualiza el carrito.');
      if (online && available < line.quantity) fail('failed-precondition', 'No hay stock suficiente.');
      const used = Math.min(available, line.quantity);
      stockChanges.set(productId, { ref: snap.ref, before: available, used });
      if (line.quantity > available) conflicts.push({ productId, productName: line.name, requestedQuantity: line.quantity, availableStock: available, shortageQuantity: line.quantity - available });
    }
    for (const c of stockChanges.values()) {
      const after = Math.max(0, c.before - c.used);
      tx.update(c.ref, { stock: after, updatedAt: FieldValue.serverTimestamp() });
      tx.set(db.collection('movements').doc(`${sale.id}_${c.ref.id}`), { productId: c.ref.id, type: 'sale_exit', quantity: c.used, stockBefore: c.before, stockAfter: after, createdAt: Timestamp.fromDate(new Date(sale.createdAt || Date.now())), cashierUid: imported ? (sale.cashierUid || uid) : uid, cashierName: imported ? (sale.cashierName || name) : name, reason: 'Venta', demo: false });
    }
    const createdAt = Timestamp.fromDate(new Date(sale.createdAt || Date.now()));
    const data = { paymentOperationId: sale.operationId || sale.id, cashierUid: imported ? (sale.cashierUid || uid) : uid,
      cashierName: imported ? (sale.cashierName || name) : name, createdAt, subtotalCents: number(sale.subtotalCents, 'Subtotal'),
      totalCents: total, method: sale.method, status: 'approved', deviceId: deviceId || sale.deviceId || '',
      importedLocal: imported, fingerprint, details, conflicts, payment: { receivedCents: sale.receivedCents || total,
        changeCents: sale.changeCents || 0, status: 'approved', simulated: true } };
    tx.set(ref, data);
    for (let i = 0; i < conflicts.length; i++) tx.set(db.collection('inventoryConflicts').doc(`${sale.id}_${i}`), { ...conflicts[i], saleId: sale.id, cashierUid: uid, cashierName: name, deviceId: deviceId || '', createdAt, resolvedAt: null });
    return { duplicate: false, sale: { id: sale.id, ...data }, conflicts };
  });
}

exports.centralApi = onCall({ timeoutSeconds: 120, memory: '512MiB' }, async (req) => {
  if (!req.auth) fail('unauthenticated', 'Inicia sesión para continuar.');
  const uid = req.auth.uid, name = req.auth.token.name || req.auth.token.email || uid;
  const { action, data = {} } = req.data || {};
  const products = db.collection('products');
  switch (action) {
    case 'session': return { uid, name, isAdmin: admin(uid) };
    case 'paymentMethods': return { methods: [{ id: 'cash', name: 'Efectivo', simulated: true }, { id: 'card', name: 'Tarjeta (simulada)', simulated: true }, { id: 'qr', name: 'Pago QR (simulado)', simulated: true }] };
    case 'syncCatalog': {
      if (!admin(uid)) fail('permission-denied', 'Se requiere administración.');
      for (const p of data.products || []) {
        const ref = products.doc(p.id);
        await db.runTransaction(async (tx) => {
          const old = await tx.get(ref);
          const fields = { name: p.name, brand: p.brand || '', presentation: p.presentation || '', category: p.category,
            priceCents: p.priceCents, barcode: p.barcode || null, imagePath: p.imagePath || null, active: p.active !== false,
            minimumStock: p.minimumStock || 0, updatedAt: FieldValue.serverTimestamp() };
          if (!old.exists) Object.assign(fields, { stock: 0, demo: false });
          tx.set(ref, fields, { merge: true });
        });
      }
      return { ok: true };
    }
    case 'updateProduct': {
      if (!admin(uid)) fail('permission-denied', 'Se requiere administración.');
      const p = data.product; const ref = products.doc(p.id); const snap = await ref.get();
      if (!snap.exists) fail('not-found', 'Producto no encontrado.');
      const update = { name: p.name, brand: p.brand || '', presentation: p.presentation || '', category: p.category, priceCents: p.priceCents, barcode: p.barcode || null, imagePath: p.imagePath || null, active: p.active, minimumStock: p.minimumStock, updatedAt: FieldValue.serverTimestamp() };
      await ref.update(update); return { product: { id: p.id, ...snap.data(), ...update } };
    }
    case 'inventoryMovement': {
      if (!admin(uid)) fail('permission-denied', 'Se requiere administración.');
      const pRef = products.doc(data.productId), moveRef = db.collection('movements').doc(data.requestId || `${Date.now()}_${data.productId}`);
      return db.runTransaction(async (tx) => {
        const [p, m] = await Promise.all([tx.get(pRef), tx.get(moveRef)]);
        if (m.exists) return { product: { id: p.id, ...p.data() }, movement: { id: m.id, ...m.data() } };
        if (!p.exists) fail('not-found', 'Producto no encontrado.');
        const before = p.data().stock || 0; const after = data.type === 'adjustment' ? number(data.targetStock, 'Stock') : before + (data.type === 'entry' ? 1 : -1) * number(data.quantity, 'Cantidad', 1);
        if (after < 0) fail('failed-precondition', 'El stock no puede ser negativo.');
        const movement = { productId: p.id, type: data.type, quantity: Math.abs(after - before), stockBefore: before, stockAfter: after, createdAt: Timestamp.now(), cashierUid: uid, cashierName: name, reason: data.reason || '', demo: false };
        tx.update(pRef, { stock: after, updatedAt: FieldValue.serverTimestamp() }); tx.set(moveRef, movement);
        return { product: { id: p.id, ...p.data(), stock: after }, movement: { id: moveRef.id, ...movement } };
      });
    }
    case 'charge': {
      const key = data.idempotencyKey; const saleId = String(key || '');
      if (!saleId) fail('invalid-argument', 'Falta identificador de venta.');
      const details = (data.items || []).map((i) => ({ ...i, brand: i.brand || '', presentation: i.presentation || '', category: i.category || '', subtotalCents: i.quantity * i.unitPriceCents }));
      const subtotalCents = details.reduce((n, i) => n + i.subtotalCents, 0);
      if (data.method === 'cash' && data.amountReceivedCents < subtotalCents) fail('failed-precondition', 'El efectivo no cubre el total.');
      const out = await processSale({ id: saleId, createdAt: nowIso(), subtotalCents, totalCents: subtotalCents, method: data.method, receivedCents: data.amountReceivedCents, changeCents: data.method === 'cash' ? data.amountReceivedCents - subtotalCents : 0, details }, uid, name, data.deviceId, false, true);
      const s = out.sale; return { data: { operationId: saleId, status: 'approved', method: data.method, totalCents: subtotalCents, amountReceivedCents: s.payment.receivedCents, changeCents: s.payment.changeCents, cashierUid: uid, createdAt: s.createdAt.toDate().toISOString(), simulated: true, centralized: true, stockUpdates: [] }, duplicate: out.duplicate };
    }
    case 'syncOfflineSales': {
      const receipts = [];
      for (const sale of data.sales || []) {
        const result = await processSale(sale, uid, name, data.deviceId);
        receipts.push({ saleId: sale.id, duplicate: result.duplicate, conflicts: result.sale.conflicts || result.conflicts || [] });
      }
      return { receipts };
    }
    case 'importLegacySales': {
      if (!admin(uid)) fail('permission-denied', 'Se requiere administración.');
      let imported = 0, skipped = 0;
      for (const sale of data.sales || []) { const r = await processSale(sale, uid, name, '', true); r.duplicate ? skipped++ : imported++; }
      return { imported, skipped };
    }
    case 'initializeDemo': {
      if (!admin(uid)) fail('permission-denied', 'Se requiere administración.');
      const setting = db.collection('settings').doc('demoInventoryV1');
      const [done, migration] = await Promise.all([setting.get(), db.collection('settings').doc('sqliteMigrationV1').get()]);
      if (done.exists || migration.data()?.legacyDemoInventoryInitialized) return { alreadyInitialized: true, stockInitialized: 0, productsPreserved: demoCatalog.length, productsAdded: 0, movementsCreated: 0 };
      let productsAdded = 0, stockInitialized = 0, movementsCreated = 0;
      for (const p of demoCatalog) {
        const ref = products.doc(p.id);
        const did = await db.runTransaction(async (tx) => {
          const old = await tx.get(ref);
          if (!old.exists) { tx.set(ref, { id: p.id, name: p.name, brand: p.brand || '', presentation: p.presentation || '', category: p.category, priceCents: p.priceCents, barcode: p.barcode || null, imagePath: p.imagePath || null, active: true, stock: p.stock, minimumStock: p.minimumStock, demo: true, updatedAt: FieldValue.serverTimestamp() }); return 'added'; }
          const history = await tx.get(db.collection('movements').where('productId', '==', p.id).limit(1));
          const v = old.data();
          if (v.name === p.name && (v.brand || '') === (p.brand || '') && (v.presentation || '') === (p.presentation || '') && (v.category || '') === p.category && v.priceCents === p.priceCents && (v.stock || 0) === 0 && history.empty) {
            tx.update(ref, { stock: p.stock, minimumStock: v.minimumStock || p.minimumStock, demo: true, updatedAt: FieldValue.serverTimestamp() }); return 'initialized';
          }
          return 'preserved';
        });
        if (did === 'added' || did === 'initialized') { productsAdded += did === 'added' ? 1 : 0; stockInitialized++; }
        if ((did === 'added' || did === 'initialized') && p.stock > 0) { await db.collection('movements').doc(`demo_${p.id}`).set({ productId: p.id, type: 'adjustment', quantity: p.stock, stockBefore: 0, stockAfter: p.stock, createdAt: Timestamp.now(), cashierUid: 'demo-seed', cashierName: 'Sistema', reason: 'Inicialización de stock ficticio', demo: true }); movementsCreated++; }
      }
      await setting.set({ initializedAt: FieldValue.serverTimestamp(), initializedBy: uid });
      return { alreadyInitialized: false, stockInitialized, productsPreserved: demoCatalog.length - productsAdded, productsAdded, movementsCreated };
    }
    case 'salesSummary': {
      const docs = await db.collection('sales').orderBy('createdAt', 'desc').limit(1000).get();
      const from = data.from ? new Date(data.from) : null, to = data.to ? new Date(data.to) : null;
      const sales = docs.docs.map((d) => ({ id: d.id, ...d.data() })).filter((s) => { const dt = s.createdAt.toDate(); return (!from || dt >= from) && (!to || dt < to) && s.status === 'approved'; });
      const sumBy = (key, labelKey) => { const map = new Map(); for (const s of sales) { const label = labelKey(s); const v = map.get(label) || { label, count: 0, total_cents: 0 }; v.count++; v.total_cents += s.totalCents; map.set(label, v); } return [...map.values()].sort((a,b) => b.total_cents-a.total_cents); };
      const byProduct = new Map(), byCategory = new Map(), daily = new Map(); let units = 0;
      for (const s of sales) { const dt = s.createdAt.toDate().toISOString().slice(0,10); const day = daily.get(dt) || { date: dt, count: 0, total_cents: 0 }; day.count++; day.total_cents += s.totalCents; daily.set(dt, day);
        for (const d of s.details || []) { units += d.quantity; const p=byProduct.get(d.productId)||{name:d.name,units:0,total_cents:0}; p.units+=d.quantity;p.total_cents+=d.subtotalCents;byProduct.set(d.productId,p); const c=byCategory.get(d.category||'Sin categoría')||{label:d.category||'Sin categoría',units:0,total_cents:0};c.units+=d.quantity;c.total_cents+=d.subtotalCents;byCategory.set(d.category||'Sin categoría',c); } }
      const [prodSnap, moveSnap] = await Promise.all([products.where('active','==',true).get(), db.collection('movements').orderBy('createdAt','desc').limit(1000).get()]);
      const productNames = new Map(prodSnap.docs.map((p) => [p.id, p.data().name || p.id]));
      const moveTotals = new Map();
      for (const m of moveSnap.docs) { const v=m.data(); const dt=v.createdAt?.toDate?.(); if (v.demo || (from && dt < from) || (to && dt >= to)) continue; const a=moveTotals.get(v.productId)||{name:productNames.get(v.productId)||v.productId,count:0,units:0}; a.count++; a.units+=v.quantity||0; moveTotals.set(v.productId,a); }
      return { totalCents: sales.reduce((n,s)=>n+s.totalCents,0), salesCount:sales.length, units,
        byMethod:sumBy('method',s=>s.method), byCashier:sumBy('cashierUid',s=>s.cashierName||s.cashierUid),
        topProducts:[...byProduct.values()].sort((a,b)=>b.units-a.units).slice(0,5), daily:[...daily.values()],
        byCategory:[...byCategory.values()], inventoryMovements:[...moveTotals.values()].sort((a,b)=>b.count-a.count).slice(0,5),
        lowStock:prodSnap.docs.map(productJson).filter(p=>!p.stock || (p.minimumStock>0&&p.stock<=p.minimumStock)).map(p=>({name:p.name,stock:p.stock||0,minimumStock:p.minimumStock||0})) };
    }
    case 'resolveConflict': {
      if (!admin(uid)) fail('permission-denied', 'Se requiere administración.');
      await db.collection('inventoryConflicts').doc(String(data.id)).update({ resolvedAt: FieldValue.serverTimestamp(), resolvedBy: uid }); return { ok: true };
    }
    default: fail('unimplemented', `Acción Firebase no implementada: ${action}`);
  }
});

exports.recognizeProducts = onCall({ timeoutSeconds: 60, memory: '512MiB', secrets: [geminiKey] }, async (req) => {
  if (!req.auth) fail('unauthenticated', 'Inicia sesión para continuar.');
  const checked = validateRecognitionRequest(req.data || {});
  if (checked.error) fail('invalid-argument', checked.error);
  const recognize = createGeminiRecognizer({ apiKey: geminiKey.value(), model: geminiModel.value() });
  if (!recognize) fail('unavailable', 'El reconocimiento Gemini no está configurado.');
  try { return await recognize(checked.value); }
  catch (_) { fail('internal', 'No se pudo completar el reconocimiento visual.'); }
});
