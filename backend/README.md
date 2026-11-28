# API académica de cobros

Servicio independiente en Node.js/Express para simular cobros. **No procesa dinero real ni recibe números de tarjeta, CVV, claves QR ni credenciales bancarias.** Tarjeta y QR son respuestas aleatorias de simulación. El efectivo se calcula en el servidor.

## Requisitos e inicio

- Node.js 22 o posterior y npm.
- Firebase Admin SDK con credenciales de servicio fuera del repositorio.

```powershell
cd backend
npm install
Copy-Item .env.example .env
$env:GOOGLE_APPLICATION_CREDENTIALS = 'C:\ruta\segura\service-account.json'
$env:GOOGLE_CLOUD_PROJECT = 'tu-proyecto-firebase'
npm start
```

No guardes el JSON de cuenta de servicio ni `.env` en Git. En Flutter, `AuthService.usuarioActual.getIdToken()` proporciona el token Bearer que la API verifica con Firebase Admin.

Para usar un emulador Android, define `PAYMENTS_API_URL=http://10.0.2.2:3000` al ejecutar Flutter. En dispositivo físico usa la IP LAN del equipo que ejecuta la API. En producción configura HTTPS; no expongas esta simulación a Internet sin TLS y controles operativos.

## Endpoints

Todas las respuestas son JSON con `ok`, `data` o `error`.

### `GET /api/health`

```json
{"ok":true,"service":"caja-registradora-api","mode":"simulation"}
```

### `GET /api/payment-methods`

Devuelve efectivo, tarjeta simulada y QR simulado.

### `POST /api/charges`

Requiere `Authorization: Bearer <Firebase ID token>` y `Idempotency-Key` (16–128 caracteres).

```json
{
  "method":"cash",
  "amountReceivedCents":1200,
  "items":[{"productId":"P1","name":"Leche","quantity":2,"unitPriceCents":450}]
}
```

La API valida cantidades, precios, suma y efectivo recibido. Respuesta:

```json
{"ok":true,"data":{"operationId":"UUID","status":"approved","method":"cash","totalCents":900,"amountReceivedCents":1200,"changeCents":300,"cashierUid":"firebase-uid","createdAt":"ISO-8601","simulated":false},"duplicate":false}
```

Tarjeta/QR devuelven `approved` o `rejected` según la tasa simulada `SIMULATION_APPROVAL_RATE` (0–1; predeterminado 0.85). Repetir mismo usuario y clave devuelve el mismo resultado. El almacén local de idempotencia vive en `data/idempotency.json` y se excluye de Git. No es una pasarela ni un procesador financiero; la tasa y los importes son académicos.

## Pruebas

```powershell
npm test
```
