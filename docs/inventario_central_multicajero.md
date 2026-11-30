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

La base central no se inicializa al arrancar el backend. Una persona administradora autenticada ejecuta Inicializar stock demo central en Inventario; Flutter llama POST /api/inventory/demo-initialize y el backend vuelve a verificar el UID contra ADMIN_UIDS. La operación usa BEGIN IMMEDIATE y comprueba dentro de ella la marca persistente demo_inventory_v1, así que las solicitudes simultáneas solo realizan una inicialización.

La operación incorpora los 70 IDs demo con cantidades ficticias variadas, mínimos 5 y movimientos is_demo=1. Si un producto demo ya existe, solo inicializa su stock cuando coincide su identidad, su saldo es cero y no tiene movimientos. Conserva saldos y mínimos ya establecidos, productos editados, movimientos y ventas históricos. Un error SQLite revierte la operación entera. La respuesta indica si ya estaba inicializado y cuántos productos se agregaron, stocks se inicializaron, movimientos se crearon y productos se conservaron. La versión local conserva su acción de stock demo en SQLite.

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
   Inventario y pulsa Inicializar stock demo central una vez. Para publicar
   productos locales adicionales o ventas antiguas, usa después Sincronizar
   catálogo e historial local.
6. Consulta el mismo producto en los dos, registra movimientos desde el
   administrador y realiza ventas. Usa actualizar en Inventario, Productos,
   Historial o Resumen para consultar los cambios del otro teléfono.

El modo HTTP está disponible solo en Android debug y para una red local de
demostración. No es apropiado para producción ni para una red pública. Para
producción se necesitaría HTTPS y controles operativos.

## Pruebas y límites

`npm test --prefix backend` comprueba que el arranque no inicializa stock,
primera y segunda inicialización explícitas, permisos, conservación de stock y
movimientos/ventas, solicitudes simultáneas, rollback ante error SQLite,
ventas concurrentes e importación local. Las pruebas usan Firebase simulado y
no sustituyen la comprobación con dos teléfonos físicos.
Para validar la demo completa, el computador debe tener credenciales Admin
válidas y `ADMIN_UIDS` debe contener el UID real de quien hará la sincronización.

### Verificación de cuentas para dos teléfonos

En Firebase Console abre Authentication > Users y copia el UID de la cuenta designada como administradora; configura ese UID en ADMIN_UIDS en el entorno del backend. Inicia sesión en los teléfonos con dos cuentas distintas. Comprueba http://<IP-LAN>:3000/api/health desde ambos. La pantalla de sesión del cliente/backend permite revisar si la cuenta que inició sesión tiene permiso de administración. No compartas la clave de servicio ni tokens.
