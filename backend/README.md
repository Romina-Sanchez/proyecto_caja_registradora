# Backend central de Caja Registradora

Backend académico con Node.js, Express y una única base SQLite persistente. El servidor central es la fuente de verdad del catálogo, stock, movimientos, ventas, pagos e idempotencia. La base se crea en `data/minimarket.sqlite` de forma predeterminada y permanece fuera de Git.

## Requisitos y configuración

- Node.js **24.x** (usa el módulo integrado `node:sqlite`; Render lo selecciona con el rango de `engines` en `package.json`).
- Firebase Authentication configurado en Flutter.
- Firebase Admin configurado en el servidor para verificar los ID tokens.

Desde PowerShell:

```powershell
cd backend
npm install
Copy-Item .env.example .env
$env:GOOGLE_APPLICATION_CREDENTIALS = 'C:\ruta-segura\firebase-admin.json'
$env:GOOGLE_CLOUD_PROJECT = 'id-del-proyecto-firebase'
$env:ADMIN_UIDS = 'uid-firebase-del-administrador'
npm start
```

`ADMIN_UIDS` es una lista separada por comas de UIDs Firebase permitidos para sincronizar/editar el catálogo y registrar cambios de inventario. Los demás usuarios autenticados pueden consultar, vender y ver el historial compartido. El servidor siempre obtiene el UID del token verificado; no acepta el UID del cajero en una venta nueva ni en un movimiento.

Para usar otra ubicación de base de datos, define `CENTRAL_DB_PATH`. Si había una instalación anterior con el JSON de idempotencia, `IDEMPOTENCY_STORE` permite importar esas claves una sola vez a SQLite. Las nuevas claves se guardan en SQLite. No borres el archivo antiguo hasta comprobar que el servidor nuevo inicia correctamente.

La API escucha en `0.0.0.0` para aceptar equipos de la misma red local. `GET /api/health` informa si está funcionando y la versión del esquema. Si Firebase Admin no está configurado, la API muestra health, pero bloquea operaciones privadas y cobros.

## Despliegue preparado para Render

El archivo `../render.yaml` prepara un Web Service con raíz `backend`, `npm ci --omit=dev`, `npm start`, health check `/api/health` y un disco persistente montado en `/var/data`. El auto deploy queda desactivado para que sincronizar la configuración no publique código automáticamente. La configuración de Blueprint no contiene credenciales.

Render asigna `PORT`; el servidor valida ese valor y escucha en `0.0.0.0`. El rango de Node en `package.json` fija la línea 24.x. En Render, si no se define `CENTRAL_DB_PATH`, el backend usa `/var/data/minimarket.sqlite`; la variable queda explícita en el Blueprint. Define también `IDEMPOTENCY_STORE=/var/data/idempotency.json` para que cualquier archivo de idempotencia heredado se lea desde el mismo volumen. Las nuevas claves idempotentes se guardan dentro de SQLite. Los archivos `-wal` y `-shm` que SQLite genera quedan junto al `.sqlite` en `/var/data`.

### Configuración inicial en el panel

1. En Render crea un Blueprint desde la raíz del repositorio y confirma el servicio `caja-registradora-api`. El servicio necesita un plan de pago porque los discos persistentes no están disponibles para servicios gratuitos.
2. En **Environment → Secret Files**, crea `firebase-admin.json` con la cuenta de servicio Firebase Admin. El Blueprint ya configura `GOOGLE_APPLICATION_CREDENTIALS=/etc/secrets/firebase-admin.json`; configura `GOOGLE_CLOUD_PROJECT` y `ADMIN_UIDS` en los valores solicitados por Render.
3. Configura `GEMINI_API_KEY` como secreto solo si habilitarás Gemini. Los valores existentes en un `.env` local no se copian automáticamente al servicio y no deben agregarse al Blueprint ni al repositorio.
4. No fijes `PORT` manualmente: Render lo asigna. Mantén una sola instancia mientras SQLite esté en el disco local del servicio.
5. Antes de importar datos existentes, crea una copia SQLite consistente y comprueba que puede restaurarse. No copies solo `minimarket.sqlite` mientras exista su WAL. El legado `idempotency.json` se puede migrar mediante `IDEMPOTENCY_STORE`; no se elimina al importarlo.
6. Tras crear el servicio, valida `https://<servicio>.onrender.com/api/health`, inicio Firebase, un usuario administrador y un cajero normal, además de las operaciones de catálogo, inventario, ventas e idempotencia. Estas comprobaciones en Render aún no se han ejecutado.

La API aplica Helmet, un límite general por IP de 600 solicitudes por 15 minutos y un límite de Gemini de 20 solicitudes por UID cada hora. Los valores se pueden configurar con `API_RATE_LIMIT_WINDOW_MS`, `API_RATE_LIMIT_MAX`, `GEMINI_RATE_LIMIT_WINDOW_MS` y `GEMINI_RATE_LIMIT_MAX`. El limitador usa memoria local; sus contadores se reinician al reiniciar el proceso. Con SQLite este despliegue debe permanecer en una instancia. Si luego se escala horizontalmente, el limitador necesitará un almacén compartido.

## Catálogo y stock inicial de demostración

El servidor arranca con la base central vacía si aún no existe. Un administrador autenticado debe usar Inicializar stock demo central en Inventario, operación que llama POST /api/inventory/demo-initialize. La API inserta los 70 IDs conocidos con cantidades ficticias variadas, mínimos 5 y movimientos is_demo=1. Si el catálogo demo ya fue sincronizado, solo inicializa productos con identidad demo coincidente, stock cero y ningún movimiento; conserva stock, mínimos no predeterminados, movimientos y ventas previos. La marca transaccional settings.demo_inventory_v1 hace la operación de una sola ejecución y coordina solicitudes simultáneas. La API devuelve cantidades agregadas de productos añadidos, stock inicializado, movimientos creados y productos conservados. Reiniciar el backend no inicializa ni modifica el inventario.

El administrador puede usar **Sincronizar catálogo e historial local** desde Inventario. Sincroniza metadata del SQLite del teléfono (incluidos productos manuales) y migra ventas locales anteriores. La sincronización conserva IDs y stock central: nunca envía el stock local como valor autoritativo. En conflictos de metadata, gana el último envío autorizado del administrador; el ajuste de existencias solo se realiza con los endpoints de inventario.

Las ventas locales anteriores se importan con su ID y cajero histórico, sin volver a descontar stock. La importación requiere administrador y es idempotente por venta/operación.

## Endpoints

Todas las rutas excepto `/api/health` y `/api/payment-methods` requieren `Authorization: Bearer <Firebase ID token>`. Las respuestas tienen `{ "ok": true, "data": ... }` o `{ "ok": false, "error": { "code", "message" } }`.

| Método y ruta | Acceso | Uso |
| --- | --- | --- |
| `GET /api/health` | Público | Estado del servicio y esquema SQLite. |
| `GET /api/payment-methods` | Público | Medios de pago académicos. |
| `GET /api/session` | Cajero | UID verificado y permiso `isAdmin`. |
| `GET /api/products` | Cajero | Catálogo activo central. Admin puede pedir `?includeInactive=true`. |
| `GET /api/products/:id` | Cajero | Producto y existencias actuales. |
| `GET /api/products/:id/stock` | Cajero | Stock y mínimo central. |
| `POST /api/catalog/sync` | Admin | Sincroniza metadata de una lista de productos sin alterar existencias. |
| `PATCH /api/products/:id` | Admin | Actualiza metadata y mínimo; no cambia stock. |
| `GET /api/inventory/movements` | Cajero | Historial; admite `productId`, `from`, `to`. |
| `GET /api/inventory/low-stock` | Cajero | Agotados y productos bajo su mínimo. |
| `POST /api/inventory/demo-initialize` | Admin | Inicializa una sola vez las existencias ficticias centrales; no se ejecuta al iniciar el servidor. |
| `POST /api/inventory/movements` | Admin | Entrada, salida justificada o ajuste transaccional. Admite `requestId` para reintentos. |
| `POST /api/charges` | Cajero | Valida precios y stock centrales; simula el cobro y guarda venta/stock. |
| `GET /api/sales` | Cajero | Historial de todos los cajeros; admite fechas y detalles. |
| `GET /api/sales/:id` | Cajero | Venta y detalle histórico. |
| `GET /api/sales/summary` | Cajero | Totales, días, medios, cajeros, productos, categorías y stock. |
| `POST /api/sales/import-local` | Admin | Importa ventas antiguas locales sin tocar stock. |

Ejemplo de cobro efectivo (los IDs y precios deben existir en el catálogo central):

```http
POST /api/charges
Authorization: Bearer <firebase-id-token>
Idempotency-Key: cashier-sale-2026-00000001
Content-Type: application/json
```

```json
{
  "method": "cash",
  "amountReceivedCents": 700,
  "items": [{"productId":"PROD009","name":"Fideos spaghetti","quantity":2,"unitPriceCents":350}]
}
```

Una respuesta aprobada incluye `centralized: true` y `stockUpdates`. En la misma transacción SQLite el servidor registra venta, detalle histórico, pago, descuento de stock y movimientos. Los rechazos no generan una venta ni descuentan existencias. Si no alcanza el stock, responde `409 INSUFFICIENT_STOCK`. Las claves de idempotencia se guardan junto a la operación; el mismo cajero y clave recuperan el resultado original, sin segundo descuento. Reutilizar una clave con otro contenido devuelve `409 IDEMPOTENCY_CONFLICT`.

Los códigos de barras, nombres, precios y existencias se consultan en el catálogo central. El precio del JSON del teléfono se compara con el precio central y no se utiliza como autoridad; un precio desactualizado devuelve `409 PRICE_CHANGED`.

## Dos teléfonos en una Wi-Fi local

1. Conecta la computadora y los dos teléfonos a la misma Wi-Fi.
2. Obtén la IP local de la computadora con `ipconfig` y copia la dirección IPv4 de la interfaz Wi-Fi, por ejemplo `192.168.1.25`.
3. Configura Firebase Admin y `ADMIN_UIDS`, inicia el backend y permite TCP entrante en el puerto 3000 en la red privada.
4. En ambos teléfonos ejecuta la app apuntando a esa IP:

```powershell
flutter run --dart-define=CENTRAL_SYNC_ENABLED=true --dart-define=CENTRAL_API_URL=http://192.168.1.25:3000 --dart-define=PAYMENTS_API_URL=http://192.168.1.25:3000
```

5. Inicia sesión en ambos con cuentas Firebase. En el teléfono administrador, abre Inventario y pulsa Inicializar stock demo central una vez. Esta operación crea el catálogo demo y el stock central. Usa Sincronizar catálogo e historial local solo para publicar productos locales adicionales e importar ventas antiguas.
6. Desde ambos teléfonos consulta el mismo producto. Registra una entrada desde el administrador, actualiza el otro teléfono, vende desde uno y verifica el stock, historial y resumen en el otro.

El modo HTTP claro solo está habilitado en el manifest Android de **debug** para la red local. En Render, Flutter debe compilarse apuntando a la URL pública `https://...`. La compilación release todavía necesita su configuración de firma de producción; Android usa la firma debug en el proyecto actual. No hay pasarela real: tarjeta y QR son simulados y no se reciben datos bancarios.

## Pruebas

```powershell
npm test
```

Las pruebas usan bases temporales separadas; verifican catálogo compartido, dos cajeros, ventas simultáneas de las últimas unidades, permisos Firebase, idempotencia tras reinicio, importación histórica e inicialización ficticia única.

### Reconocimiento Gemini sin clave en Flutter

El endpoint POST /api/recognition/products exige un token Firebase verificado. El teléfono envía la foto (JPEG, PNG o WebP, hasta 3 MiB) y el catálogo al backend. La clave del proveedor solo se lee de GEMINI_API_KEY en backend/.env y nunca se incluye en Flutter. GEMINI_MODEL es opcional. Sin GEMINI_API_KEY, la API devuelve 503 GEMINI_UNAVAILABLE y el cliente permite seguir con búsqueda manual o códigos de barras. La foto enviada se procesa con Google Gemini. No registres payloads, claves ni tokens en logs.

En Firebase Console > Authentication > Users identifica cuentas distintas para los dos cajeros; el UID autorizado debe estar en ADMIN_UIDS. Para compilar ambos teléfonos, usa la IPv4 actual de Wi-Fi:

    flutter build apk --debug --dart-define=CENTRAL_SYNC_ENABLED=true --dart-define=CENTRAL_API_URL=http://<IP-LAN>:3000 --dart-define=PAYMENTS_API_URL=http://<IP-LAN>:3000

Con esta configuración GEMINI_API_URL toma CENTRAL_API_URL. Si usas el modo local en un teléfono físico, pasa GEMINI_API_URL con la misma IP LAN para el proxy de reconocimiento, sin activar CENTRAL_SYNC_ENABLED.
