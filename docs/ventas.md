# Ventas, cobros e historial

La base local sube de SQLite v4 a v6. La migración v5→v6 agrega existencias y movimientos de inventario, manteniendo catálogo y ventas existentes; los productos antiguos reciben stock cero, sin movimientos inventados. En modo local, los cobros aprobados se guardan en una transacción SQLite del teléfono. En modo central, el backend valida precio y stock, registra la venta central y el cliente conserva una instantánea para el comprobante; el historial y resumen compartidos se consultan en el servidor. Cada detalle copia los datos vendidos para conservar el histórico aunque cambie el catálogo. Consulta inventario_resumen_ventas.md y inventario_central_multicajero.md para las reglas de stock y sincronización.

## Ejecutar la API

Consulta [backend/README.md](../backend/README.md) para instalación y endpoints. Se requiere Node.js 22+, `npm install` y credenciales Firebase Admin fuera del repositorio. Sin credenciales, la API inicia para diagnóstico (`GET /api/health`) pero rechaza cobros con `503`.

En Android Emulator, el backend en el equipo anfitrión está en `http://10.0.2.2:3000`; se puede ejecutar así:

```powershell
flutter run --dart-define=PAYMENTS_API_URL=http://10.0.2.2:3000
```

Para un teléfono físico usa la IP LAN del equipo. La compilación debug permite HTTP local; una compilación de producción debe usar HTTPS. El nombre de tienda se configura con `--dart-define=STORE_NAME="Nombre de tienda"`.

## Comportamiento

- `GET /api/payment-methods` devuelve efectivo, tarjeta y QR. Los métodos locales desactivados se ocultan en el cobro.
- `POST /api/charges` exige un Firebase ID token y `Idempotency-Key`. La API calcula la suma de los renglones; en efectivo calcula el vuelto. Tarjeta y QR pueden aprobarse o rechazarse de forma simulada.
- En modo local, al aprobar, SQLite valida y descuenta el stock y guarda movimientos, venta, detalles y pago de forma atómica. En modo central, el servidor valida el precio y saldo compartidos, y guarda esos registros y el descuento en su transacción SQLite; el teléfono guarda una instantánea para el comprobante. La idempotencia central reutiliza el resultado sin descontar otra vez.
- El historial y resumen consultan SQLite local en modo local y el backend en modo central. El comprobante se puede compartir como texto y advierte que no es documento tributario.

Esta es una simulación académica: en modo central el servidor valida contra el catálogo y los precios centrales, pero no se conecta a una entidad financiera. No ingresar datos de tarjeta o credenciales financieras.
