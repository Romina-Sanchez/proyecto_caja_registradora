require('dotenv').config();
const path = require('node:path');
const fs = require('node:fs');
const { createApp } = require('./app');
const { createGeminiRecognizer } = require('./gemini_service');

let verifyToken;
try {
  const hasServiceAccountFile = process.env.GOOGLE_APPLICATION_CREDENTIALS &&
    fs.existsSync(process.env.GOOGLE_APPLICATION_CREDENTIALS);
  const hasManagedCredentials = Boolean(process.env.K_SERVICE && process.env.GOOGLE_CLOUD_PROJECT);
  if (!process.env.GOOGLE_CLOUD_PROJECT || (!hasServiceAccountFile && !hasManagedCredentials)) {
    throw new Error('Faltan GOOGLE_CLOUD_PROJECT o credenciales Admin válidas.');
  }
  const { initializeApp, cert, applicationDefault, getApps } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  if (getApps().length === 0) {
    const credential = hasServiceAccountFile
      ? cert(JSON.parse(fs.readFileSync(process.env.GOOGLE_APPLICATION_CREDENTIALS, 'utf8')))
      : applicationDefault();
    initializeApp({
      credential,
      projectId: process.env.GOOGLE_CLOUD_PROJECT,
    });
  }
  // Signature/issuer/expiry are checked without a revocation lookup so a
  // previously signed-in cashier can use the store LAN during internet outages.
  verifyToken = (token) => getAuth().verifyIdToken(token, false);
} catch (error) {
  console.error('Firebase Admin no está listo. Los cobros quedarán temporalmente deshabilitados. Configura GOOGLE_APPLICATION_CREDENTIALS y GOOGLE_CLOUD_PROJECT.', error.message);
}

const approvalRate = Number(process.env.SIMULATION_APPROVAL_RATE ?? 0.85);
if (!Number.isFinite(approvalRate) || approvalRate < 0 || approvalRate > 1) {
  throw new Error('SIMULATION_APPROVAL_RATE debe estar entre 0 y 1.');
}
const databasePath = path.resolve(process.env.CENTRAL_DB_PATH || './data/minimarket.sqlite');
const legacyIdempotencyFile = process.env.IDEMPOTENCY_STORE
  ? path.resolve(process.env.IDEMPOTENCY_STORE)
  : path.resolve('./data/idempotency.json');
const adminUids = (process.env.ADMIN_UIDS || '')
  .split(',')
  .map((uid) => uid.trim())
  .filter(Boolean);
const app = createApp({
  verifyToken,
  authRequired: true,
  approvalRate,
  databasePath,
  legacyIdempotencyFile,
  adminUids,
  recognizeProducts: createGeminiRecognizer({
    apiKey: process.env.GEMINI_API_KEY,
    model: process.env.GEMINI_MODEL,
  }),
});
const port = Number(process.env.PORT || 3000);
app.listen(port, '0.0.0.0', () => console.log(`API central lista en el puerto ${port}; SQLite: ${databasePath}`));
