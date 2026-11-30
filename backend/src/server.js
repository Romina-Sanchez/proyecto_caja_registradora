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
  verifyToken = (token) => getAuth().verifyIdToken(token, true);
} catch (error) {
  console.error('Firebase Admin no está listo. Los cobros quedarán temporalmente deshabilitados. Configura GOOGLE_APPLICATION_CREDENTIALS y GOOGLE_CLOUD_PROJECT.', error.message);
}

const approvalRate = Number(process.env.SIMULATION_APPROVAL_RATE ?? 0.85);
if (!Number.isFinite(approvalRate) || approvalRate < 0 || approvalRate > 1) {
  throw new Error('SIMULATION_APPROVAL_RATE debe estar entre 0 y 1.');
}
function positiveIntegerEnv(name, fallback) {
  const value = Number(process.env[name] ?? fallback);
  if (!Number.isSafeInteger(value) || value <= 0) {
    throw new Error(`${name} debe ser un entero positivo.`);
  }
  return value;
}

const dataDirectory = process.env.RENDER ? '/var/data' : path.resolve('./data');
const databasePath = path.resolve(
  process.env.CENTRAL_DB_PATH || path.join(dataDirectory, 'minimarket.sqlite'),
);
const legacyIdempotencyFile = process.env.IDEMPOTENCY_STORE
  ? path.resolve(process.env.IDEMPOTENCY_STORE)
  : path.join(path.dirname(databasePath), 'idempotency.json');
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
  rateLimits: {
    api: {
      windowMs: positiveIntegerEnv('API_RATE_LIMIT_WINDOW_MS', 15 * 60 * 1000),
      limit: positiveIntegerEnv('API_RATE_LIMIT_MAX', 600),
    },
    gemini: {
      windowMs: positiveIntegerEnv('GEMINI_RATE_LIMIT_WINDOW_MS', 60 * 60 * 1000),
      limit: positiveIntegerEnv('GEMINI_RATE_LIMIT_MAX', 20),
    },
  },
  recognizeProducts: createGeminiRecognizer({
    apiKey: process.env.GEMINI_API_KEY,
    model: process.env.GEMINI_MODEL,
  }),
});
const port = Number(process.env.PORT || 3000);
if (!Number.isInteger(port) || port < 1 || port > 65535) {
  throw new Error('PORT debe ser un puerto TCP entero entre 1 y 65535.');
}
const server = app.listen(port, '0.0.0.0', () => {
  console.log(`API central lista en el puerto ${port}; SQLite: ${databasePath}`);
});

let shuttingDown = false;
function shutdown() {
  if (shuttingDown) return;
  shuttingDown = true;
  server.close(() => {
    app.locals.centralDb.close();
  });
}
process.once('SIGTERM', shutdown);
process.once('SIGINT', shutdown);
