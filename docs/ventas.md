# Ventas y sincronización

Los cobros se validan con una Cloud Function autenticada. Firebase obtiene el cajero desde la sesión verificada, valida el precio y el stock, y guarda la venta y el movimiento de existencias en una transacción. Los IDs persistentes hacen idempotente el reintento. Efectivo, tarjeta y QR son simulados.

Cuando se pierde internet, el servicio de ventas mantiene la venta en SQLite local junto a sus detalles y medio de pago. La cola sobrevive a reinicios, se reintenta al reanudar la app y desde el indicador de sincronización. La venta conserva su precio histórico. Si el stock central ya no alcanza, se importa la venta y se registra un conflicto de inventario para revisión administrativa.

Las ventas guardadas antes de habilitar la cola no se envían automáticamente. Un administrador puede importarlas desde Inventario como historial; esta operación no vuelve a descontar stock. Consulta el README para habilitar Firebase y [la guía multicajero](inventario_central_multicajero.md) para probarlo en dispositivos.
