# Ventas, cobros e historial

La base local sube de SQLite v4 a v6. La migración v5→v6 agrega existencias y movimientos de inventario, manteniendo el catálogo y las ventas existentes. Los productos antiguos reciben stock explícito cero, sin movimientos inventados. Los cobros se escriben en una transacción local solo después de una respuesta `approved` verificada de la API. Cada detalle copia nombre, marca, presentación, categoría, cantidad y precio unitario para conservar el histórico si el catálogo cambia. Consulta [inventario_resumen_ventas.md](inventario_resumen_ventas.md) para las reglas de stock y el panel de ventas.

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
- Al aprobar, SQLite valida y descuenta el stock, guarda los movimientos de venta, venta, detalles y pago de forma atómica. Si el stock es insuficiente, hay rechazo, error de red o fallo local, el carrito no se vacía ni se registra una venta local parcial. Los fallos de red o registro local reutilizan la misma clave al reintentar; una nueva tentativa tras un rechazo obtiene una clave nueva.
- El historial y el comprobante se consultan desde SQLite, incluso sin red. El comprobante se puede compartir como texto y advierte que no es documento tributario.

Esta es una simulación académica: el servidor valida los importes declarados por el cliente, pero no tiene un catálogo central de precios ni se conecta a una entidad financiera. No ingresar datos de tarjeta o credenciales financieras.
