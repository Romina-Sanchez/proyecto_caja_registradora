# Inventario central y uso con varios cajeros

## Fuente central y modo local

El backend Node/Express guarda catálogo, stock, movimientos, ventas, pagos y
claves de idempotencia en una base SQLite del servidor. La app conserva SQLite
v6 como caché local y para mantener comprobantes disponibles en el teléfono.
Al activar `CENTRAL_SYNC_ENABLED=true`, catálogo, consultas de stock,
movimientos, historial y resumen consultan al servidor. Las ventas se validan
en el servidor independientemente del stock visible en Flutter. Si la API no
responde, una venta o movimiento central no se presenta como completado.

El servidor rechaza ventas con precio desactualizado o stock insuficiente. En
una venta aprobada guarda venta, detalle histórico, pago, deducción y
movimientos en una misma transacción SQLite. Idempotencia e inventario viven en
la misma base central. Los cobros continúan siendo académicos: efectivo se
calcula en el servidor y tarjeta/QR solo se simulan.

## Permisos

La API verifica cada Firebase ID token con Firebase Admin y toma UID/nombre de
la identidad verificada. Las consultas y ventas están disponibles para cajeros
autenticados. Solo UID incluidos en `ADMIN_UIDS` pueden sincronizar/editar
metadata del catálogo, cambiar mínimos, registrar entradas/salidas/ajustes e
importar ventas locales anteriores. El cliente no puede cambiar stock por el
endpoint de catálogo.

Sincronizar metadata es una operación explícita de administrador. Conserva IDs
y existencias centrales; las ediciones de metadata autorizadas se resuelven con
la última escritura. Las ventas locales preexistentes se importan por ID de
operación y sin descontar stock de nuevo. No se inventan ventas históricas.

## Stock de demostración

En una base central nueva se cargan los 70 IDs de demostración con cantidades
ficticias variadas, stock mínimo 5 y movimientos iniciales marcados
`demo=true`. Una marca persistente de inicialización evita duplicar esas
cantidades o movimientos en reinicios. Productos que ya existían en la base
central no reciben cambios de existencias silenciosos. El administrador puede
ajustar luego el stock central.

El archivo `backend/src/demo_catalog.json` documenta las cantidades y datos
iniciales. Las ventas reales registradas durante la demostración no se marcan
como movimientos ficticios.

## Configurar una demostración local

Los pasos completos, endpoints, permisos y ejemplos están en
[backend/README.md](../backend/README.md). En resumen:

1. Configura Node 22.5+, Firebase Admin y `ADMIN_UIDS` en el computador.
2. Inicia `npm start` dentro de `backend/`.
3. Obtén la IPv4 Wi-Fi del computador con `ipconfig` y deja que la red privada
   acepte TCP/3000.
4. En cada teléfono usa:

```powershell
flutter run --dart-define=CENTRAL_SYNC_ENABLED=true --dart-define=CENTRAL_API_URL=http://192.168.1.25:3000 --dart-define=PAYMENTS_API_URL=http://192.168.1.25:3000
```

5. Inicia sesión en ambos teléfonos. En uno con UID administrador abre
   Inventario y pulsa sincronizar catálogo e historial local.
6. Consulta el mismo producto en los dos, registra movimientos desde el
   administrador y realiza ventas. Usa actualizar en Inventario, Productos,
   Historial o Resumen para consultar los cambios del otro teléfono.

El modo HTTP está disponible solo en Android debug y para una red local de
demostración. No es apropiado para producción ni para una red pública. Para
producción se necesitaría HTTPS y controles operativos.

## Pruebas y límites

`backend/npm test` ejecuta pruebas de clientes/cajeros simulados sobre la misma
SQLite, ventas concurrentes, permisos, reinicio, idempotencia, stock demo e
importación local. Las pruebas no usan Firebase real ni dos teléfonos físicos.
Para validar la demo completa, el computador debe tener credenciales Admin
válidas y `ADMIN_UIDS` debe contener el UID real de quien hará la sincronización.
